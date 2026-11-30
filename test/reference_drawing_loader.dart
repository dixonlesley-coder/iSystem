// Reference buildings — the shared LOADER behind the drawing-set export
// (`reference_drawing_set_export_test.dart`) and the issued-drawing parity
// test (`issued_drawing_parity_test.dart`): each of the five fixtures loaded
// through the same store intents the `reference_*_app_test.dart` suites use,
// with the project identity a user types (name, Document control sign-off).
import 'dart:convert' show utf8;
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;

import 'package:file_picker/file_picker.dart';
// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx/store/annotation_store.dart';
import 'package:mechx/store/app_state.dart';
import 'package:mechx/store/document_control_store.dart';
import 'package:mechx/store/electrical_feed.dart';
import 'package:mechx/store/electrical_store.dart';
import 'package:mechx/store/fire_store.dart';
import 'package:mechx/store/grid_store.dart';
import 'package:mechx/store/models/sheet.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx_engine/geometry/dxf_drawing.dart' show DxfBounds;
import 'package:mechx_engine/geometry/structural_grid.dart';
import 'package:mechx_engine/report/plan_setting_out.dart'
    show planGridFitReserveMm;
import 'package:mechx_engine/report/plan_symbols.dart'
    show GridAxis, ReferenceGrid;
import 'package:mechx_engine/sizing/fire_sprinkler.dart' show FireHazardClass;
import 'package:mechx_engine/units.dart' show Length;

import 'reference_board_floors.dart';
import '../packages/mechx_engine/test/reference/apartment.dart' as apt;
import '../packages/mechx_engine/test/reference/arch_background.dart';
import '../packages/mechx_engine/test/reference/arch_inputs.dart';
import '../packages/mechx_engine/test/reference/house.dart' as house;
import '../packages/mechx_engine/test/reference/office.dart' as office;
import '../packages/mechx_engine/test/reference/reference_building.dart';
import '../packages/mechx_engine/test/reference/shophouse.dart' as shop;
import '../packages/mechx_engine/test/reference/tower.dart' as tower;


/// A save dialog that "chooses" [path] without any OS UI.
class FakeSavePicker extends FilePickerPlatform {
  final String path;
  FakeSavePicker(this.path);

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async =>
      path;
}

/// One room drawn with the Room tool (fields common to every fixture's room).
typedef RefRoom = ({
  String name,
  String sheetId,
  int floorIndex,
  double ax,
  double ay,
  double bx,
  double by,
  Object roomType,
  Object? equipment,
});

class RefDrawingSpec {
  final String key;
  final String projectName;
  final ReferenceBuilding Function() build;
  final Size sheetPx;
  final FeedStrategy feed;
  final bool fireLightHazard;
  final List<RefRoom> rooms;
  final void Function(ProviderContainer c)? extra;
  final void Function(ProviderContainer c)? afterElectrical;
  const RefDrawingSpec({
    required this.key,
    required this.projectName,
    required this.build,
    required this.sheetPx,
    required this.feed,
    this.fireLightHazard = false,
    this.rooms = const [],
    this.extra,
    this.afterElectrical,
  });
}

const String _mepBoard = 'mep-equipment';

/// The MEP board onto PP-E (FRC) — the same `connectFeeder` + `setCircuit`
/// intents the apartment / tower app suites run.
void _refeedMep(ProviderContainer c, String essentialId, {Length? length}) {
  final store = c.read(electricalProjectProvider.notifier);
  final before = c.read(electricalProjectProvider);
  if (!before.panels.any((p) => p.id == _mepBoard)) return;
  final parent = before.panels
      .where((p) => p.circuits.any((w) => w.feedsPanelId == _mepBoard))
      .firstOrNull;
  if (parent?.id == essentialId) return;
  final r = store.connectFeeder(essentialId, _mepBoard);
  if (!r.connected) return;
  final way = c
      .read(electricalProjectProvider)
      .panels
      .firstWhere((p) => p.id == essentialId)
      .circuits
      .firstWhere((w) => w.feedsPanelId == _mepBoard);
  store.setCircuit(essentialId, way.id, cableType: 'FRC', length: length);
}

List<RefRoom> _rooms(Iterable<dynamic> rs, {bool equipment = false}) => [
      for (final dynamic r in rs)
        (
          name: r.name as String,
          sheetId: r.sheetId as String,
          floorIndex: r.floorIndex as int,
          ax: r.ax as double,
          ay: r.ay as double,
          bx: r.bx as double,
          by: r.by as double,
          roomType: r.roomType as Object,
          equipment: equipment ? r.equipment as Object : null,
        ),
    ];

final List<RefDrawingSpec> kRefDrawingSpecs = [
  RefDrawingSpec(
    key: 'house',
    projectName: 'Rumah Contoh',
    build: house.buildHouse,
    sheetPx: const Size(1684, 1190),
    feed: FeedStrategy.downfeed,
  ),
  RefDrawingSpec(
    key: 'shophouse',
    projectName: 'Ruko Contoh',
    build: shop.buildShophouse,
    sheetPx: const Size(1684, 1190),
    feed: FeedStrategy.downfeed,
    rooms: _rooms(shop.kShophouseRooms),
  ),
  RefDrawingSpec(
    key: 'office',
    projectName: 'Kantor Contoh',
    build: office.buildOffice,
    sheetPx: const Size(2384, 1684),
    feed: FeedStrategy.upfeed,
    fireLightHazard: true,
    rooms: _rooms(office.kOfficeRooms),
  ),
  RefDrawingSpec(
    key: 'apartment',
    projectName: 'Apartemen Contoh',
    build: apt.buildApartment,
    sheetPx: const Size(2384, 1684),
    feed: FeedStrategy.downfeed,
    fireLightHazard: true,
    rooms: _rooms(apt.kApartmentRooms),
    afterElectrical: (c) => _refeedMep(c, apt.kAptEssentialPanelId),
  ),
  RefDrawingSpec(
    key: 'tower',
    projectName: 'Menara Contoh 30',
    build: tower.buildTower,
    sheetPx: const Size(4200, 1800),
    feed: FeedStrategy.downfeed,
    fireLightHazard: true,
    rooms: _rooms(tower.kTowerRooms, equipment: true),
    extra: (c) {
      c.read(ductSettingsProvider.notifier)
        ..setShape(tower.kTowerDuctShape)
        ..setMethod(tower.kTowerDuctMethod);
      c.read(mepDutyFeedEnabledProvider.notifier).enable();
    },
    afterElectrical: (c) => _refeedMep(c, tower.kTowerEssentialPanelId,
        length: const Length(10)),
  ),
];

/// The generated architectural part plans of [spec] (consultant-draft round
/// O): ONE building derived from the fixture [b] (default: `spec.build()`),
/// one part plan per sheet. Pure — nothing is written.
///
/// [hints] (round O fix) are what the issued sheets of a first export print
/// over each sheet — the plotted scale and every tag box / stroke / detail
/// window — so every room name prints whole, clear of them, at 2.5 mm; they
/// move names only (never a wall or the part-plan window).
///
/// [grids] (round K-7) sizes each part-plan window for a sheet that also
/// prints the structural grid: the viewport less what the fit reserves for
/// the bubbles ([referenceGridStripM]), so the grid costs no scale rung.
ArchPlanSet referenceArchPlans(RefDrawingSpec spec,
        {ReferenceBuilding? b,
        Map<String, ArchSheetHint> hints = const {},
        bool grids = false}) =>
    buildReferenceArchPlans(
      b ?? spec.build(),
      rooms: [
        for (final r in spec.rooms)
          (
            name: r.name,
            sheetId: r.sheetId,
            ax: r.ax,
            ay: r.ay,
            bx: r.bx,
            by: r.by,
          ),
      ],
      program: kReferenceArchPrograms[spec.key]!,
      sheetW: spec.sheetPx.width,
      sheetH: spec.sheetPx.height,
      hints: hints,
      viewportInsetM: grids ? referenceGridStripM : 0,
      // Round K fix — the set issued with setting-out names the fixture's
      // rooms itself (name over area): the background does not repeat them.
      appNamesFixtureRooms: grids,
    );

/// The strip (paper metres) an issued plan's FIT reserves on each axis for
/// the bubbles of a two-family grid whose labels fit the standard bubble —
/// the engine's own [planGridFitReserveMm] for an issued sheet: the bubbles
/// stand in the 7.5 mm fit margin, 1.5 mm off the viewport edge, so only
/// 7.92 + 1.5 - 7.5 = 1.92 mm is taken from the viewport (round K fix).
final double referenceGridStripM = planGridFitReserveMm(
        const ReferenceGrid(
            columns: [GridAxis('A', 0)], rows: [GridAxis('1', 0)]),
        issued: true) /
    1000;

/// The background DXF text of every sheet of [spec], by sheet id. Pure.
Map<String, String> referenceBackgroundTexts(RefDrawingSpec spec,
    {ReferenceBuilding? b,
    Map<String, ArchSheetHint> hints = const {},
    bool grids = false}) {
  final set = referenceArchPlans(spec, b: b, hints: hints, grids: grids);
  return {
    for (final e in set.bySheet.entries)
      e.key: referenceArchPlanDxf(e.value, sheetH: spec.sheetPx.height),
  };
}

/// One axis of a reference building's structural grid on one sheet.
typedef RefGridAxis = ({GridFamily family, double position, String label});

/// The structural grid of [spec] per sheet (consultant-draft round K-7): the
/// ONE grid the round-O generator derived for the building
/// (`ArchBuilding.grid`, sheet px — its outer lines ARE the outline, so no
/// axis lies beyond the building), lettered once for the whole building —
/// columns A, B, C ... left to right, rows 1, 2, 3 ... top to bottom
/// ([canonicalGridLabels]) — and, on each sheet, the axes that cross that
/// sheet's part-plan window. An axis outside the window is not drawn on that
/// sheet (the part plan does not show that bay), so a label always names the
/// same building line on every sheet. Pure.
Map<String, List<RefGridAxis>> referenceGridFor(RefDrawingSpec spec,
    {ArchPlanSet? plans}) {
  final set = plans ?? referenceArchPlans(spec, grids: true);
  final grid = set.building.grid;
  final cols = canonicalGridLabels(GridFamily.column).take(grid.xs.length).toList();
  final rows = canonicalGridLabels(GridFamily.row).take(grid.ys.length).toList();
  const eps = 1e-6;
  return {
    for (final e in set.bySheet.entries)
      e.key: [
        for (final (i, x) in grid.xs.indexed)
          if (x >= e.value.view.x0 - eps && x <= e.value.view.x1 + eps)
            (family: GridFamily.column, position: x, label: cols[i]),
        for (final (i, y) in grid.ys.indexed)
          if (y >= e.value.view.y0 - eps && y <= e.value.view.y1 + eps)
            (family: GridFamily.row, position: y, label: rows[i]),
      ],
  };
}

/// The folder the background files of building [key] are written to.
Directory referenceBackgroundDir(String key) =>
    Directory('${Directory.systemTemp.path}/mechx_ref_background/$key');

/// The content-addressed file name of a background [text]: the first 16 hex
/// digits of its SHA-256 and its byte length. The parse cache keys a file on
/// path + size + modified time, and Windows reads modified times at one
/// second, so a name that changes with the content can never serve a stale
/// parse; identical typical floors share one file (and one parse).
String referenceBackgroundFileName(String text) {
  final bytes = utf8.encode(text);
  final hash = sha256.convert(bytes).toString().substring(0, 16);
  return 'bg-$hash-${bytes.length}.dxf';
}

/// Writes [text] under its content-addressed name in [dir] and returns the
/// path. Safe under parallel test processes: an existing file with the same
/// content is reused; otherwise the text goes to a name unique to this
/// process and moment and is renamed over the target, and a rename that
/// loses the race accepts the winner's (identical) file.
String writeReferenceBackground(Directory dir, String text) {
  dir.createSync(recursive: true);
  final target = File('${dir.path}/${referenceBackgroundFileName(text)}');
  bool same() {
    try {
      return target.existsSync() && target.readAsStringSync() == text;
    } on FileSystemException {
      return false;
    }
  }

  if (same()) {
    // Reused: refresh its modified time, so the housekeeping pass of a
    // parallel test process (which removes files untouched for 2 days) can
    // never delete a file this load is about to hand to a sheet.
    try {
      target.setLastModifiedSync(DateTime.now());
    } on FileSystemException {
      // Best effort (a read-only folder): the file is still usable.
    }
    return target.path;
  }
  final tmp = File('${target.path}.$pid.'
      '${DateTime.now().microsecondsSinceEpoch}.tmp')
    ..writeAsStringSync(text, flush: true);
  try {
    tmp.renameSync(target.path);
  } on FileSystemException {
    try {
      if (tmp.existsSync()) tmp.deleteSync();
    } on FileSystemException {
      // Best effort: the housekeeping pass removes a stray tmp later.
    }
    if (!same()) rethrow;
  }
  return target.path;
}

/// Best-effort housekeeping: background and tmp files in [dir] untouched
/// for 2 days go ([writeReferenceBackground] touches every file it reuses,
/// so a file in use is never that old). Never fails a load.
void _sweepBackgrounds(Directory dir) {
  try {
    if (!dir.existsSync()) return;
    final cutoff = DateTime.now().subtract(const Duration(days: 2));
    for (final f in dir.listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last;
      if (!name.endsWith('.dxf') && !name.endsWith('.tmp')) continue;
      if (f.lastModifiedSync().isBefore(cutoff)) f.deleteSync();
    }
  } on FileSystemException {
    // Another process is sweeping, or the file is open: leave it.
  }
}

/// [showcase] (consultant-draft presentation round) dresses the issued set the
/// way a consultant's tender issue reads — owner / consultant / address /
/// issue status and a recorded revision history. Only the drawing-set export
/// passes it (for the office).
///
/// [background] (consultant-draft round O; default: [showcase]) loads every
/// sheet with its generated architectural background — a part plan of the
/// one building derived from the fixture, registered 1:1 on the sheet frame
/// — so the issued plans print the screened-grey underlay. A background is
/// a DISPLAY substrate: no calibration, length, size, head, verdict or BOM
/// figure reads it (`reference_arch_background_neutral_test.dart`).
///
/// With the default arguments nothing above is applied, so every other test
/// using this loader stays byte-identical and no pin moves.
///
/// [backgroundHints] (round O fix) — see [referenceArchPlans]; only the
/// drawing-set export measures and passes them.
///
/// [grids] (consultant-draft round K-7; default false) places the building's
/// structural grid ([referenceGridFor]) on every sheet through the Grid
/// tool's own store intent. A grid is setting-out only: no size, length,
/// head, verdict or BOM figure reads it.
Future<void> loadRefDrawingSpec(ProviderContainer c, RefDrawingSpec spec,
    {bool showcase = false,
    bool? background,
    bool grids = false,
    Map<String, ArchSheetHint> backgroundHints = const {}}) async {
  final b = spec.build();
  final withBackground = background ?? showcase;
  final backgroundPaths = <String, String>{};
  if (withBackground) {
    final dir = referenceBackgroundDir(spec.key);
    _sweepBackgrounds(dir);
    for (final e
        in referenceBackgroundTexts(spec,
                b: b, hints: backgroundHints, grids: grids)
            .entries) {
      backgroundPaths[e.key] = writeReferenceBackground(dir, e.value);
    }
  }
  String? backgroundFor(String sheetId) => backgroundPaths[sheetId];

  c.read(sheetsControllerProvider.notifier).loadSheets(
    [
      for (final s in b.sheets)
        Sheet(
          id: s.id,
          name: s.name,
          sizePx: spec.sheetPx,
          dxfPath: backgroundFor(s.id),
          dxfFrame: withBackground
              ? DxfBounds(0, 0, spec.sheetPx.width, spec.sheetPx.height)
              : null,
        ),
    ],
    sheetFloors: {for (final s in b.sheets) s.id: s.floorIndex},
  );
  final project = c.read(projectControllerProvider.notifier)
    ..setFloors(b.building.floors);
  for (final MapEntry(:key, :value) in b.calibrations.entries) {
    project.setCalibration(key, value);
  }
  if (grids) {
    final store = c.read(gridLinesProvider.notifier);
    for (final e in referenceGridFor(spec).entries) {
      for (final a in e.value) {
        final r = store.add(
            sheetId: e.key,
            family: a.family,
            position: a.position,
            label: a.label);
        if (!r.ok) {
          throw StateError('grid ${a.label} of ${spec.key} / ${e.key} refused');
        }
      }
    }
  }
  c.read(feedStrategyProvider.notifier).set(spec.feed);
  c.read(occupancyProvider.notifier).set(b.occupancy);
  c.read(populationProvider.notifier).set(b.population);
  c.read(demandUseProvider.notifier).pick(b.demandUse);
  if (spec.fireLightHazard) {
    c.read(fireHazardProvider.notifier).set(FireHazardClass.lightHazard);
  }
  spec.extra?.call(c);
  c.read(networkControllerProvider.notifier).loadNetwork(b.network);
  final rooms = c.read(roomAreasProvider.notifier);
  for (final r in spec.rooms) {
    final id = rooms.add(
      sheetId: r.sheetId,
      floorIndex: r.floorIndex,
      ax: r.ax,
      ay: r.ay,
      bx: r.bx,
      by: r.by,
    )!;
    final dynamic d = rooms;
    d.setRoomType(id, r.roomType);
    if (r.equipment != null) d.setEquipment(id, r.equipment);
    rooms.setName(id, r.name);
  }
  c.read(electricalProjectProvider.notifier).setProject(b.electrical);
  await Future<void>.delayed(Duration.zero);
  spec.afterElectrical?.call(c);
  await Future<void>.delayed(Duration.zero);
  // Drawing backlog C-2 — every board on its own floor (the Panel
  // inspector's 'Riser floor' intent).
  setReferenceBoardFloors(c);
  await Future<void>.delayed(Duration.zero);

  // Project identity, as typed on the Projects page / Document control card.
  project.setName(spec.projectName);
  c.read(documentControlProvider.notifier)
    ..setPreparedBy('AB')
    ..setCheckedBy('CD')
    ..setApprovedBy('EF')
    ..setRevisionTag('A');
  if (showcase) applyRefShowcaseIdentity(c);
}

/// Consultant-draft round A — the showcase project identity (title-block
/// OWNER / CONSULTANT / ADDRESS / STATUS rows and a two-row revision table).
void applyRefShowcaseIdentity(ProviderContainer c) {
  c.read(documentControlProvider.notifier)
    ..setOwnerName('PT Graha Nusantara Properti')
    ..setConsultantName('PT Rekayasa MEP Indonesia')
    ..setProjectAddress('Jl. Jenderal Sudirman Kav. 52-53, Senayan, '
        'Kebayoran Baru, Jakarta Selatan 12190')
    ..setIssueStatus('UNTUK TENDER')
    ..addRevision('2026-10-15', 'Konsep desain MEP', rev: '0')
    ..addRevision('2026-11-20', 'Untuk tender', rev: 'A');
}
