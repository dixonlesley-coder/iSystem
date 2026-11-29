// Reference buildings — the shared LOADER behind the drawing-set export
// (`reference_drawing_set_export_test.dart`) and the issued-drawing parity
// test (`issued_drawing_parity_test.dart`): each of the five fixtures loaded
// through the same store intents the `reference_*_app_test.dart` suites use,
// with the project identity a user types (name, Document control sign-off).
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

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
import 'package:mechx/store/models/sheet.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx_engine/geometry/dxf_drawing.dart' show DxfBounds;
import 'package:mechx_engine/sizing/fire_sprinkler.dart' show FireHazardClass;
import 'package:mechx_engine/units.dart' show Length;

import 'reference_board_floors.dart';
import '../packages/mechx_engine/test/reference/apartment.dart' as apt;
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

/// [showcase] (consultant-draft presentation round) dresses the issued set the
/// way a consultant's tender issue reads — owner / consultant / address /
/// issue status and a recorded revision history. Only the drawing-set export
/// passes it (for the office), so every other test using this loader stays
/// byte-identical and no pin moves.
Future<void> loadRefDrawingSpec(ProviderContainer c, RefDrawingSpec spec,
    {bool showcase = false}) async {
  final b = spec.build();
  // Consultant-draft round D — the showcase sheets carry an architectural
  // background (a small generated R12 DXF per sheet, registered on the
  // sheet frame), so the issued plans print the screened-grey underlay.
  Directory? bgDir;
  if (showcase) {
    // One fixed folder per building (rewritten each load, never piling up).
    bgDir = Directory('${Directory.systemTemp.path}/mechx_ref_background/'
        '${spec.key}')
      ..createSync(recursive: true);
  }
  String? backgroundFor(String sheetId) {
    final dir = bgDir;
    if (dir == null) return null;
    // Round L fix 2 — ONE footprint for the building: the outline wraps
    // what is drawn on EVERY floor (all sheets share one pixel space), so
    // the architectural background is the same on each plan and the plans
    // issue at one scale (it used to change size floor by floor).
    final pts = <(double, double)>[
      for (final n in b.network.nodes) (n.x, n.y),
      for (final r in spec.rooms) ...[(r.ax, r.ay), (r.bx, r.by)],
      for (final p in b.electrical.panels) ...[
        if (p.layoutPos != null) (p.layoutPos!.x, p.layoutPos!.y),
        for (final w in p.circuits)
          if (w.loadPos != null) (w.loadPos!.x, w.loadPos!.y),
      ],
    ];
    final path = '${dir.path}/$sheetId.dxf';
    File(path).writeAsStringSync(referenceBackgroundDxf(spec.sheetPx, pts));
    return path;
  }

  c.read(sheetsControllerProvider.notifier).loadSheets(
    [
      for (final s in b.sheets)
        Sheet(
          id: s.id,
          name: s.name,
          sizePx: spec.sheetPx,
          dxfPath: backgroundFor(s.id),
          dxfFrame: showcase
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

/// Consultant-draft round D — a small architectural background for one
/// showcase sheet, as a minimal R12 DXF (ENTITIES only, every edge a LINE,
/// columns as CIRCLEs). Pure: the same inputs give the same text.
///
/// World units are SHEET PIXELS with y UP (the sheet is loaded with
/// `dxfFrame = DxfBounds(0, 0, W, H)`, so world (x, H − y) lands exactly on
/// sheet pixel (x, y)). It draws
///   * (consultant-draft round H) NO rectangle on the sheet frame when
///     there is content — an architectural plan is its building, not a
///     border round the whole sheet, so the issued plan fits what the
///     background DRAWS (the sheet's `dxfFrame` keeps the registration);
///   * the building outline at the drawn content's bounding box [points]
///     (sheet px, y down) grown by 40 px,
///   * a core box (a fifth of the outline, centred) and
///   * a 4 x 3 grid of column circles (radius 8 px) on the outline.
/// An empty [points] draws the frame rectangle only (a drawable file).
String referenceBackgroundDxf(Size sheetPx, List<(double, double)> points) {
  final w = sheetPx.width, h = sheetPx.height;
  final b = StringBuffer();
  void g(int code, Object v) {
    b.writeln(code);
    b.writeln(v is double ? v.toStringAsFixed(3) : v);
  }

  // Sheet px (y down) → world (y up).
  double wy(double y) => h - y;
  void line(double x1, double y1, double x2, double y2) {
    g(0, 'LINE');
    g(8, 'A-WALL');
    g(10, x1);
    g(20, wy(y1));
    g(11, x2);
    g(21, wy(y2));
  }

  void rect(double x0, double y0, double x1, double y1) {
    line(x0, y0, x1, y0);
    line(x1, y0, x1, y1);
    line(x1, y1, x0, y1);
    line(x0, y1, x0, y0);
  }

  g(0, 'SECTION');
  g(2, 'ENTITIES');
  if (points.isEmpty) rect(0, 0, w, h);
  if (points.isNotEmpty) {
    var x0 = double.infinity, y0 = double.infinity;
    var x1 = double.negativeInfinity, y1 = double.negativeInfinity;
    for (final (x, y) in points) {
      x0 = math.min(x0, x);
      y0 = math.min(y0, y);
      x1 = math.max(x1, x);
      y1 = math.max(y1, y);
    }
    // Clamped inside the frame by a column radius, so nothing leaves it.
    const pad = 40.0, r = 8.0;
    x0 = math.max(r, x0 - pad);
    y0 = math.max(r, y0 - pad);
    x1 = math.min(w - r, x1 + pad);
    y1 = math.min(h - r, y1 + pad);
    rect(x0, y0, x1, y1);
    final cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
    final cw = (x1 - x0) / 10, ch = (y1 - y0) / 10;
    rect(cx - cw, cy - ch, cx + cw, cy + ch);
    for (var i = 0; i < 4; i++) {
      for (var j = 0; j < 3; j++) {
        g(0, 'CIRCLE');
        g(8, 'A-COLS');
        g(10, x0 + (x1 - x0) * i / 3);
        g(20, wy(y0 + (y1 - y0) * j / 2));
        g(40, r);
      }
    }
  }
  g(0, 'ENDSEC');
  g(0, 'EOF');
  return b.toString();
}
