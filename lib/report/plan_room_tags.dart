// Consultant-draft round K (2026-11-28) — the rooms an issued plan names.
//
// ONE helper turns the Room tool's rooms on a (sheet, floor) into the
// engine's [PlanRoomTag] list, so the plan PDF and the plan DXF name the
// same rooms with the same areas:
//
//  * the name is the room's own; a room still carrying its seeded name
//    (`Room 7`) prints through the drawing-string table (`RUANG 7` /
//    `ROOM 7`), so an untouched default follows the drawing language;
//  * the area is the NET area the Rooms inspector and the air sizing read
//    ([RoomArea.netAreaM2]); null on an uncalibrated sheet;
//  * the label may not sit inside a smaller room drawn in this one
//    ([RoomArea.smallerRoomsInside] — the rooms the net area subtracts).
library;

import 'dart:math' as math;

import 'package:mechx_engine/report/drawing_strings.dart';
import 'package:mechx_engine/report/plan_setting_out.dart';

import '../store/annotation_store.dart';

/// The seeded room name (`RoomAreaController.add`): `Room <n>`.
final RegExp _seededRoomName = RegExp(r'^Room (\d+)$');

/// The name a room prints on an issued drawing: its own, or — while it is
/// still the seeded `Room n` — `<RUANG | ROOM> n` in [language] (bilingual
/// sheets print notes and callouts in Indonesian, as everywhere).
String planRoomPrintName(String name, DrawingLanguage language) {
  final m = _seededRoomName.firstMatch(name.trim());
  if (m == null) return name;
  return '${DrawingStrings(language).note(DwgText.roomDefault)} ${m.group(1)}';
}

/// The [PlanRoomTag]s of [rooms] on ([sheetId], [floorIndex]).
/// [metersPerPixel] is the sheet's calibration (null ⇒ names only).
List<PlanRoomTag> planRoomTagsOf(
  List<RoomArea> rooms, {
  required String sheetId,
  required int floorIndex,
  required double? metersPerPixel,
  DrawingLanguage language = kDefaultDrawingLanguage,
}) {
  final here = [
    for (final r in rooms)
      if (r.sheetId == sheetId && r.floorIndex == floorIndex) r,
  ];
  return [
    for (final r in here)
      PlanRoomTag(
        name: planRoomPrintName(r.name, language),
        areaM2: metersPerPixel == null || !(metersPerPixel > 0)
            ? null
            : r.netAreaM2(metersPerPixel, rooms),
        ax: r.ax,
        ay: r.ay,
        bx: r.bx,
        by: r.by,
        excludePx: [
          for (final s in r.smallerRoomsInside(here))
            (
              minX: math.min(s.ax, s.bx),
              minY: math.min(s.ay, s.by),
              maxX: math.max(s.ax, s.bx),
              maxY: math.max(s.ay, s.by),
            ),
        ],
      ),
  ];
}
