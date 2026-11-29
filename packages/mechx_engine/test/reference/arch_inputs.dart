// Reference buildings — the INPUTS of the generated architectural
// backgrounds (consultant-draft round O): one typology program per building
// and the adapter from each fixture's own room list. Test support; the
// fixture files are not edited and no pixel coordinate is authored here.
library;

import 'apartment.dart' as apt;
import 'arch_background.dart';
import 'house.dart' as house;
import 'office.dart' as office;
import 'reference_building.dart';
import 'shophouse.dart' as shop;
import 'tower.dart' as tower;

/// The five reference buildings, in issue order.
const List<String> kReferenceArchKeys = [
  'house',
  'shophouse',
  'office',
  'apartment',
  'tower',
];

/// The sheet size (px) each building's sheets are loaded at — the same
/// figures the app-side drawing loader states (`kRefDrawingSpecs`).
const Map<String, ({double w, double h})> kReferenceArchSheetPx = {
  'house': (w: 1684, h: 1190),
  'shophouse': (w: 1684, h: 1190),
  'office': (w: 2384, h: 1684),
  'apartment': (w: 2384, h: 1684),
  'tower': (w: 4200, h: 1800),
};

const Map<String, String> _homeNames = {
  'wetWc': 'KM/WC',
  'wetBath': 'KM. MANDI',
  'wetSink': 'DAPUR',
  'plant': 'R. POMPA',
  'stairs': 'TANGGA',
  'lift': 'LIFT',
  'shaft': 'SHAFT',
};

const Map<String, String> _workNames = {
  'wetWc': 'TOILET',
  'wetBath': 'KM. MANDI',
  'wetSink': 'PANTRY',
  'plant': 'R. POMPA',
  'stairs': 'TANGGA',
  'lift': 'LIFT',
  'shaft': 'SHAFT',
};

/// Typology parameters. Bays are structural modules in metres, multiples of
/// the 0.5 m grid lattice.
///
///  * house — 3 m bays, no lift;
///  * shophouse row — 6 m bays (the unit pitch), a party wall on every
///    interior x grid line, no lift;
///  * office — 8 m bays, 1 lift;
///  * apartment — 7.5 m x 6 m bays, 2 lifts (a 6 m x-bay needs 8 bays =
///    48 m, wider than the 2384 px sheet at 0.02 m/px);
///  * tower — 8 m bays, 3 lifts.
const Map<String, ArchProgram> kReferenceArchPrograms = {
  'house': ArchProgram(
    typology: ArchTypology.house,
    bayXM: 3,
    bayYM: 3,
    lifts: 0,
    squareColumns: true,
    names: {..._homeNames, 'open': 'R. KELUARGA'},
  ),
  'shophouse': ArchProgram(
    typology: ArchTypology.shophouseRow,
    bayXM: 6,
    bayYM: 6,
    lifts: 0,
    partyWallsOnEveryXLine: true,
    squareColumns: true,
    names: {..._homeNames, 'open': 'TOKO'},
  ),
  'office': ArchProgram(
    typology: ArchTypology.office,
    bayXM: 8,
    bayYM: 8,
    lifts: 1,
    names: {..._workNames, 'open': 'KANTOR'},
  ),
  'apartment': ArchProgram(
    typology: ArchTypology.apartment,
    bayXM: 7.5,
    bayYM: 6,
    lifts: 2,
    names: {..._homeNames, 'open': 'KORIDOR'},
  ),
  'tower': ArchProgram(
    typology: ArchTypology.tower,
    bayXM: 8,
    bayYM: 8,
    lifts: 3,
    names: {..._workNames, 'open': 'KANTOR'},
  ),
};

/// The fixture's own build function per key.
ReferenceBuilding referenceArchFixture(String key) => switch (key) {
      'house' => house.buildHouse(),
      'shophouse' => shop.buildShophouse(),
      'office' => office.buildOffice(),
      'apartment' => apt.buildApartment(),
      'tower' => tower.buildTower(),
      _ => throw ArgumentError.value(key, 'key', 'not a reference building'),
    };

/// The rooms the fixture drew, as the generator reads them (house: none).
List<ArchRoomInput> referenceArchRooms(String key) => switch (key) {
      'house' => const [],
      'shophouse' => [
          for (final r in shop.kShophouseRooms)
            (
              name: r.name,
              sheetId: r.sheetId,
              ax: r.ax.toDouble(),
              ay: r.ay.toDouble(),
              bx: r.bx.toDouble(),
              by: r.by.toDouble(),
            ),
        ],
      'office' => [
          for (final r in office.kOfficeRooms)
            (
              name: r.name,
              sheetId: r.sheetId,
              ax: r.ax.toDouble(),
              ay: r.ay.toDouble(),
              bx: r.bx.toDouble(),
              by: r.by.toDouble(),
            ),
        ],
      'apartment' => [
          for (final r in apt.kApartmentRooms)
            (
              name: r.name,
              sheetId: r.sheetId,
              ax: r.ax.toDouble(),
              ay: r.ay.toDouble(),
              bx: r.bx.toDouble(),
              by: r.by.toDouble(),
            ),
        ],
      'tower' => [
          for (final r in tower.kTowerRooms)
            (
              name: r.name,
              sheetId: r.sheetId,
              ax: r.ax.toDouble(),
              ay: r.ay.toDouble(),
              bx: r.bx.toDouble(),
              by: r.by.toDouble(),
            ),
        ],
      _ => throw ArgumentError.value(key, 'key', 'not a reference building'),
    };

/// The generated part plans of reference building [key] built on [b]
/// (default: the fixture as its build function returns it).
ArchPlanSet referenceArchPlanSet(String key, {ReferenceBuilding? b}) {
  final size = kReferenceArchSheetPx[key]!;
  return buildReferenceArchPlans(
    b ?? referenceArchFixture(key),
    rooms: referenceArchRooms(key),
    program: kReferenceArchPrograms[key]!,
    sheetW: size.w,
    sheetH: size.h,
  );
}
