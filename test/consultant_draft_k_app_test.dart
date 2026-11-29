// Consultant-draft round K (2026-11-28), stage K-4 — setting-out on the
// issued plans, through the app's ONE plan renderer (`buildIssuedPlanSet` +
// `issuedPlanSheetFiles`, the builder the submittal package and the
// standalone exports share):
//
//  * the plan prints the NET room area the Rooms inspector shows
//    (`RoomArea.netAreaM2` through `roomAreaLabel`), and never puts the outer
//    room's label inside the room nested in it;
//  * a room still carrying its seeded name prints `RUANG n`;
//  * an old-style project whose grid is only reference lines still prints it;
//  * the PDF and the DXF carry the same figures and room strings.
import 'dart:convert' show latin1;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/report/plan_room_tags.dart';
import 'package:mechx/store/annotation_store.dart';
import 'package:mechx/store/grid_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/reference_line_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx/ui/inspector/project_panel.dart'
    show buildIssuedPlanSet, issuedPlanSheetFiles;
import 'package:mechx_engine/geometry/structural_grid.dart';
import 'package:mechx_engine/report/drawing_strings.dart';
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
  test('a seeded room name follows the drawing language; a renamed one is '
      'printed as entered', () {
    expect(planRoomPrintName('Room 1', DrawingLanguage.bilingual), 'RUANG 1');
    expect(planRoomPrintName('Room 12', DrawingLanguage.indonesian),
        'RUANG 12');
    expect(planRoomPrintName('Room 3', DrawingLanguage.english), 'ROOM 3');
    expect(planRoomPrintName('Meeting', DrawingLanguage.bilingual), 'Meeting');
    expect(planRoomPrintName('Room A', DrawingLanguage.bilingual), 'Room A');
  });

  test('planRoomTagsOf: the net area and the excluded rectangles come from '
      'the rule the Rooms inspector area uses', () {
    // An 8 x 6 m office (0.02 m/px: 400 x 300 px) with a 3 x 2 m meeting
    // room (150 x 100 px) inside: net 48 - 6 = 42 m2.
    const office = RoomArea(
        id: 'a', sheetId: 's', floorIndex: 0, ax: 100, ay: 100, bx: 500, by: 400,
        name: 'Office');
    const meeting = RoomArea(
        id: 'b', sheetId: 's', floorIndex: 0, ax: 200, ay: 200, bx: 350, by: 300,
        name: 'Room 2');
    // Same size as the office, overlapping: never nested in it.
    const twin = RoomArea(
        id: 'c', sheetId: 's', floorIndex: 0, ax: 300, ay: 100, bx: 700, by: 400,
        name: 'Twin');
    // Another floor: not this plan's.
    const upstairs = RoomArea(
        id: 'd', sheetId: 's', floorIndex: 1, ax: 100, ay: 100, bx: 500, by: 400,
        name: 'Upstairs');
    const rooms = [office, meeting, twin, upstairs];
    final tags = planRoomTagsOf(rooms,
        sheetId: 's', floorIndex: 0, metersPerPixel: 0.02);
    expect([for (final t in tags) t.name], ['Office', 'RUANG 2', 'Twin']);
    final o = tags[0];
    expect(o.areaM2, closeTo(42, 1e-9));
    expect(o.areaM2, office.netAreaM2(0.02, rooms));
    expect(roomAreaLabel(o.areaM2!), '42.0 m2');
    expect(o.excludePx,
        [(minX: 200.0, minY: 200.0, maxX: 350.0, maxY: 300.0)]);
    // The meeting room is whole; the twin overlaps the office but neither
    // is smaller, so neither subtracts nor excludes the other... the twin
    // does contain part of the meeting room (x 300..350): 8 x 6 less
    // 1 x 2 m = 46 m2, and it must keep its label off that part.
    expect(tags[1].areaM2, closeTo(6, 1e-9));
    expect(tags[1].excludePx, isEmpty);
    expect(tags[2].areaM2, closeTo(46, 1e-9));
    expect(tags[2].excludePx,
        [(minX: 200.0, minY: 200.0, maxX: 350.0, maxY: 300.0)]);
    // Uncalibrated: names only.
    expect(
        planRoomTagsOf(rooms, sheetId: 's', floorIndex: 0, metersPerPixel: null)
            .every((t) => t.areaM2 == null),
        isTrue);
  });

  testWidgets('the issued house plan prints the grid, setting-out figures and '
      'the net room areas, the same in PDF and DXF', (tester) async {
    final spec = kRefDrawingSpecs.firstWhere((s) => s.key == 'house');
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester.runAsync(() => loadRefDrawingSpec(c, spec));
    final ref = await _refOf(tester, c);
    final sheet = c.read(sheetsControllerProvider).sheets.first;
    final mpp =
        c.read(projectControllerProvider).calibrationFor(sheet.id)!.metersPerPixel;
    final grid = c.read(gridLinesProvider.notifier);
    for (final (family, pos) in [
      (GridFamily.column, 200.0),
      (GridFamily.column, 900.0),
      (GridFamily.row, 150.0),
      (GridFamily.row, 800.0),
    ]) {
      expect(grid.add(sheetId: sheet.id, family: family, position: pos).ok,
          isTrue);
    }
    final floor = c
        .read(sheetsControllerProvider)
        .floorFor(sheet.id, c.read(projectControllerProvider).building.levelCount);
    final rooms = c.read(roomAreasProvider.notifier);
    // A big room (seeded name 'Room n') with a named room inside it.
    final outer = rooms.add(
        sheetId: sheet.id, floorIndex: floor, ax: 250, ay: 200, bx: 850, by: 750);
    final inner = rooms.add(
        sheetId: sheet.id, floorIndex: floor, ax: 450, ay: 400, bx: 650, by: 550);
    expect(outer, isNotNull);
    expect(inner, isNotNull);
    final all = c.read(roomAreasProvider);
    final outerRoom = all.firstWhere((r) => r.id == outer);
    final innerRoom = all.firstWhere((r) => r.id == inner);
    expect(RegExp(r'^Room \d+$').hasMatch(outerRoom.name), isTrue);
    final outerNo = RegExp(r'\d+').firstMatch(outerRoom.name)!.group(0);
    final innerNo = RegExp(r'\d+').firstMatch(innerRoom.name)!.group(0);

    final set =
        (await tester.runAsync(() => buildIssuedPlanSet(ref, today: '2026-11-28')))!;
    final files = issuedPlanSheetFiles(ref, set, sheet);
    final pdf = latin1.decode(files.planPdf);
    final dxf = files.planDxf;

    // The room strings: the seeded names in the drawing language, and the
    // NET areas exactly as the Rooms inspector formats them.
    final outerArea = roomAreaLabel(outerRoom.netAreaM2(mpp, all));
    final innerArea = roomAreaLabel(innerRoom.netAreaM2(mpp, all));
    expect(outerRoom.netAreaM2(mpp, all),
        closeTo(outerRoom.areaM2(mpp) - innerRoom.areaM2(mpp), 1e-9));
    final roomTexts = _dxfTexts(dxf, kDxfLayerRoomName);
    expect(roomTexts, contains('RUANG $outerNo'));
    expect(roomTexts, contains('RUANG $innerNo'));
    expect(roomTexts, contains(outerArea));
    expect(roomTexts, contains(innerArea));
    for (final t in roomTexts) {
      expect(pdf, contains('($t) Tj'), reason: t);
    }
    // Grid bubbles: the four labels, the same in both.
    expect(_dxfTexts(dxf, kDxfLayerGrid)..sort(), ['1', '2', 'A', 'B']);
    // Figures: bare integers, at most 24, the same multiset in the PDF.
    final figures = _dxfTexts(dxf, 'G-ANNO-DIMS');
    expect(figures, isNotEmpty);
    expect(figures.length, lessThanOrEqualTo(kPlanSettingOutMaxDims));
    for (final f in figures) {
      expect(RegExp(r'^\d+$').hasMatch(f), isTrue, reason: f);
      expect(pdf, contains('($f) Tj'), reason: f);
    }
    // The legend states the convention (an issued sheet wraps its notes to
    // the strip's width, so the note is matched by its first words).
    final note = const DrawingStrings(DrawingLanguage.bilingual)
        .note(DwgText.settingOutNote);
    final head = note.split(' ').take(2).join(' ');
    expect(head, 'DIMENSI SETTING-OUT');
    expect(pdf, contains('($head'));
    expect(dxf, contains(head));
  });

  testWidgets('an old-style project whose grid is only axis-aligned reference '
      'lines still prints it', (tester) async {
    final spec = kRefDrawingSpecs.firstWhere((s) => s.key == 'house');
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester.runAsync(() => loadRefDrawingSpec(c, spec));
    final ref = await _refOf(tester, c);
    final sheet = c.read(sheetsControllerProvider).sheets.first;
    final lines = c.read(referenceLinesProvider.notifier);
    lines.add(sheetId: sheet.id, x1: 300, y1: 100, x2: 300, y2: 900);
    lines.add(sheetId: sheet.id, x1: 100, y1: 250, x2: 1200, y2: 250);
    expect(c.read(gridLinesProvider), isEmpty);
    final set =
        (await tester.runAsync(() => buildIssuedPlanSet(ref, today: '2026-11-28')))!;
    final files = issuedPlanSheetFiles(ref, set, sheet);
    final pdf = latin1.decode(files.planPdf);
    expect(_dxfTexts(files.planDxf, kDxfLayerGrid)..sort(), ['1', 'A']);
    expect(pdf, contains('[8 3 2 3] 0 d'));
    expect(pdf, contains('(A) Tj'));
    // No grid at all: no grid layer entity, no chain dash, no note.
    final c2 = ProviderContainer();
    addTearDown(c2.dispose);
    await tester.runAsync(() => loadRefDrawingSpec(c2, spec));
    final ref2 = await _refOf(tester, c2);
    final set2 = (await tester
        .runAsync(() => buildIssuedPlanSet(ref2, today: '2026-11-28')))!;
    final files2 = issuedPlanSheetFiles(
        ref2, set2, c2.read(sheetsControllerProvider).sheets.first);
    expect(latin1.decode(files2.planPdf), isNot(contains('[8 3 2 3] 0 d')));
    expect(_dxfTexts(files2.planDxf, kDxfLayerGrid), isEmpty);
    expect(_dxfTexts(files2.planDxf, 'G-ANNO-DIMS'), isEmpty);
    expect(files2.planDxf, isNot(contains('DIMENSI SETTING-OUT')));
    expect(latin1.decode(files2.planPdf),
        isNot(contains('DIMENSI SETTING-OUT')));
  });
}
