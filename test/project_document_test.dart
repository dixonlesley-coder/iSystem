import 'dart:convert';

import 'package:flutter/widgets.dart' show Brightness, Offset, Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/data/autosave.dart';
import 'package:mechx/data/project_document.dart';
import 'package:mechx/store/annotation_store.dart';
import 'package:mechx/store/grid_store.dart';
import 'package:mechx/store/models/sheet.dart';
import 'package:mechx/store/reference_line_store.dart';
import 'package:mechx/ui/canvas/viewport.dart';
import 'package:mechx_engine/electrical/control/starter.dart';
import 'package:mechx_engine/electrical/earthing.dart';
import 'package:mechx_engine/electrical/load_kind.dart';
import 'package:mechx_engine/electrical/model.dart';
import 'package:mechx_engine/electrical/sources.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/geometry/structural_grid.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/sizing/fire_sprinkler.dart';
import 'package:mechx_engine/sizing/network_sizing.dart';
import 'package:mechx_engine/sizing/room_air.dart';
import 'package:mechx_engine/standards/custom_fixture.dart';
import 'package:mechx_engine/standards/ventilation.dart';
import 'package:mechx_engine/standards/duct_products.dart';
import 'package:mechx_engine/standards/pipe_products.dart';
import 'package:mechx_engine/standards/puil.dart'
    show CableInstallMethod, ConductorInsulation, ConductorMaterial;
import 'package:mechx_engine/standards/sni.dart';
import 'package:mechx_engine/units.dart';

void main() {
  test('encodes and decodes a full project losslessly', () {
    const doc = ProjectDocument(
      projectName: 'Tower A',
      floors: [Floor('Ground', Length(4.0)), Floor('L1', Length(3.5))],
      calibrations: {'s1': ScaleCalibration(0.02)},
      staleCalibrations: {'s1'}, // J1 — plan replaced, unverified
      sheets: [
        Sheet(id: 's1', name: 'Ground Floor', sizePx: Size(1684, 1190)),
        Sheet(
          id: 'p#0',
          name: 'plan p1',
          pdfPath: '/x/plan.pdf',
          sizePx: Size(800, 600),
        ),
        Sheet(
          id: 'cad#0',
          name: 'cad plan',
          dxfPath: '/x/plan.dxf',
          sizePx: Size(1684, 900),
        ),
        Sheet(
          id: 'dwg#0',
          name: 'dwg plan',
          dxfPath: '/cache/plan.dxf',
          dwgPath: '/x/plan.dwg',
          sizePx: Size(1684, 1000),
        ),
      ],
      viewports: {
        's1': ViewportTransform(scale: 0.5, offset: Offset(12, 34)),
      },
      sheetFloors: {'p#0': 1},
      network: Network(
        nodes: [
          NetNode(
            id: 'n0',
            sheetId: 's1',
            x: 10,
            y: 20,
            floorIndex: 0,
            role: NodeRole.plant,
            elevation: Length(30),
            component: NodeComponent.roofTank,
            electricalLoadW: 1500, // motorised-equipment load override
          ),
          NetNode(
            id: 'n1',
            sheetId: 's1',
            x: 110,
            y: 20,
            floorIndex: 0,
            role: NodeRole.fixture,
            airflow: FlowRate(0.045), // 45 L/s
            fittingType: JunctionFitting.wye, // user fitting override
          ),
          NetNode(
            id: 'n2',
            sheetId: 's1',
            x: 110,
            y: 20,
            floorIndex: 1,
            role: NodeRole.fixture,
            fixture: PlumbingFixture.lavatory,
            mountHeight: Length(1.4), // per-node wall height
          ),
        ],
        edges: [
          NetEdge(id: 'e0', fromId: 'n0', toId: 'n1', service: ServiceType.coldWater),
          NetEdge(
            id: 'e1',
            fromId: 'n1',
            toId: 'n2',
            service: ServiceType.coldWater,
            kind: EdgeKind.riser,
          ),
        ],
      ),
    );

    final decoded = ProjectDocument.decode(doc.encode());

    expect(decoded.version, ProjectDocument.currentVersion);
    expect(decoded.projectName, 'Tower A');
    expect(decoded.floors.length, 2);
    expect(decoded.floors.first.height.meters, 4.0);
    expect(decoded.calibrations['s1']?.metersPerPixel, 0.02);
    expect(decoded.staleCalibrations, {'s1'}); // J1
    expect(decoded.sheets.length, 4);
    expect(decoded.sheets[1].pdfPath, '/x/plan.pdf');
    expect(decoded.sheets[1].sizePx, const Size(800, 600));
    expect(decoded.sheets.first.pdfPath, isNull);
    // DXF-backed sheet round-trips its dxfPath (and carries no pdfPath).
    expect(decoded.sheets[2].dxfPath, '/x/plan.dxf');
    expect(decoded.sheets[2].pdfPath, isNull);
    expect(decoded.sheets[2].sizePx, const Size(1684, 900));
    expect(decoded.sheets[1].dxfPath, isNull);
    // DWG-backed sheet round-trips both the converted dxfPath + the dwg source.
    expect(decoded.sheets[3].dxfPath, '/cache/plan.dxf');
    expect(decoded.sheets[3].dwgPath, '/x/plan.dwg');
    expect(decoded.sheets[2].dwgPath, isNull);
    expect(decoded.network.nodes.length, 3);
    expect(decoded.network.nodes[1].x, 110);
    // node role / explicit elevation / fixture type round-trip
    expect(decoded.network.nodes[0].role, NodeRole.plant);
    expect(decoded.network.nodes[0].elevation?.meters, 30);
    expect(decoded.network.nodes[0].component, NodeComponent.roofTank);
    expect(decoded.network.nodes[0].electricalLoadW, 1500);
    // a node with no component loads it as null
    expect(decoded.network.nodes[1].component, isNull);
    expect(decoded.network.nodes[1].electricalLoadW, isNull);
    expect(decoded.network.nodes[2].role, NodeRole.fixture);
    expect(decoded.network.nodes[2].fixture, PlumbingFixture.lavatory);
    expect(decoded.network.nodes[2].mountHeight?.meters, closeTo(1.4, 1e-9));
    // a node without a mountHeight loads it as null (role default)
    expect(decoded.network.nodes[0].mountHeight, isNull);
    expect(decoded.network.nodes[1].role, NodeRole.fixture);
    expect(decoded.network.nodes[1].airflow?.inLitersPerSecond, closeTo(45, 1e-9));
    expect(decoded.network.nodes[1].fixture, isNull);
    // fitting-type override round-trips; an unset node loads as null (auto)
    expect(decoded.network.nodes[1].fittingType, JunctionFitting.wye);
    expect(decoded.network.nodes[0].fittingType, isNull);
    expect(decoded.network.edges.length, 2);
    expect(decoded.network.edges[0].service, ServiceType.coldWater);
    expect(decoded.network.edges[1].kind, EdgeKind.riser);
    // viewport + sheet→floor mapping round-trip
    expect(decoded.viewports['s1']?.scale, 0.5);
    expect(decoded.viewports['s1']?.offset, const Offset(12, 34));
    expect(decoded.sheetFloors['p#0'], 1);
  });

  test('groundIndex (basements) round-trips; absent ⇒ 0; a bad index clamps', () {
    const doc = ProjectDocument(
      projectName: 'B',
      floors: [
        Floor('Basement 1', Length(3)),
        Floor('Ground', Length(4)),
        Floor('L1', Length(3.5)),
      ],
      groundIndex: 1,
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    final decoded = ProjectDocument.decode(doc.encode());
    expect(decoded.groundIndex, 1);

    // A no-basement doc omits the key entirely (byte-identical to before).
    const flat = ProjectDocument(
      projectName: 'F',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    expect(flat.toJson()['project'].containsKey('ground_index'), isFalse);
    expect(ProjectDocument.decode(flat.encode()).groundIndex, 0);

    // A corrupt out-of-range index clamps into the floor stack, never throws.
    final bad = Map<String, dynamic>.from(doc.toJson());
    (bad['project'] as Map)['ground_index'] = 99;
    expect(ProjectDocument.fromJson(bad).groundIndex, 2);
  });

  test('design settings round-trip (occupancy, feed, ducts, rainfall, fire, theme)',
      () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      settings: DesignSettings(
        occupancy: Occupancy.assembly,
        upfeed: true,
        ductShape: DuctShape.rectangular,
        ductMethod: DuctSizingMethod.equalFriction,
        rainfallMmPerHr: 275,
        runoffCoefficientStorm: 0.75,
        fireHazard: FireHazardClass.ordinaryHazard2,
        brightness: Brightness.light,
      ),
    );
    final decoded = ProjectDocument.decode(doc.encode());
    final s = decoded.settings;
    expect(s.occupancy, Occupancy.assembly);
    expect(s.upfeed, isTrue);
    expect(s.ductShape, DuctShape.rectangular);
    expect(s.ductMethod, DuctSizingMethod.equalFriction);
    expect(s.rainfallMmPerHr, 275);
    expect(s.runoffCoefficientStorm, 0.75);
    expect(s.fireHazard, FireHazardClass.ordinaryHazard2);
    expect(s.brightness, Brightness.light);
  });

  test('measurement annotations round-trip; an old file loads none', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [Sheet(id: 's1', name: 'P', sizePx: Size(100, 100))],
      network: Network(),
      measurements: [
        Measurement(
            id: 'm0', sheetId: 's1', floorIndex: 1, ax: 0, ay: 0, bx: 30, by: 40),
      ],
    );
    final decoded = ProjectDocument.decode(doc.encode());
    expect(decoded.measurements, hasLength(1));
    final m = decoded.measurements.first;
    expect(m.id, 'm0');
    expect(m.sheetId, 's1');
    expect(m.floorIndex, 1);
    expect(m.pixelLength, closeTo(50, 1e-9));

    // A document without the measurements key loads an empty list.
    const bare = ProjectDocument(
      projectName: 'Y',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    expect(ProjectDocument.decode(bare.encode()).measurements, isEmpty);
  });

  test('tank areas round-trip; an old file loads none', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [Sheet(id: 's1', name: 'P', sizePx: Size(100, 100))],
      network: Network(),
      tanks: [
        TankArea(
          id: 't0',
          sheetId: 's1',
          floorIndex: 0,
          ax: 0,
          ay: 0,
          bx: 200,
          by: 100,
          depthM: 2.5,
          material: TankMaterial.concrete,
          name: 'Ground reservoir',
        ),
      ],
    );
    final decoded = ProjectDocument.decode(doc.encode());
    expect(decoded.tanks, hasLength(1));
    final t = decoded.tanks.first;
    expect(t.name, 'Ground reservoir');
    expect(t.depthM, 2.5);
    expect(t.material, TankMaterial.concrete);
    expect(t.volumeM3(0.01), closeTo(5.0, 1e-9)); // 2.0 m^2 x 2.5 m

    const bare = ProjectDocument(
      projectName: 'Y',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    expect(ProjectDocument.decode(bare.encode()).tanks, isEmpty);
  });

  test('room areas round-trip; an old file loads none', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [Sheet(id: 's1', name: 'P', sizePx: Size(100, 100))],
      network: Network(),
      rooms: [
        RoomArea(
          id: 'r0',
          sheetId: 's1',
          floorIndex: 0,
          ax: 0,
          ay: 0,
          bx: 200,
          by: 100,
          roomType: RoomType.meetingRoom,
          ceilingHeightM: 2.7,
          achOverride: 9,
          equipmentKind: AirEquipmentKind.ahu,
          name: 'Boardroom',
        ),
      ],
    );
    final decoded = ProjectDocument.decode(doc.encode());
    expect(decoded.rooms, hasLength(1));
    final r = decoded.rooms.first;
    expect(r.name, 'Boardroom');
    expect(r.roomType, RoomType.meetingRoom);
    expect(r.ceilingHeightM, 2.7);
    expect(r.achOverride, 9);
    expect(r.equipmentKind, AirEquipmentKind.ahu);
    // 2.0 m^2 x 2.7 m x 9 ACH / 3600 = 0.0135 m^3/s.
    expect(r.sizing(0.01)!.airflow.cubicMetersPerSecond,
        closeTo(2.0 * 2.7 * 9 / 3600, 1e-12));

    const bare = ProjectDocument(
      projectName: 'Y',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    expect(ProjectDocument.decode(bare.encode()).rooms, isEmpty);
  });

  test('reference lines round-trip; an old file loads none', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [Sheet(id: 's1', name: 'P', sizePx: Size(100, 100))],
      network: Network(),
      referenceLines: [
        ReferenceLine(
          id: 'rl0',
          sheetId: 's1',
          x1: 0,
          y1: 0,
          x2: 30,
          y2: 40,
          label: 'Shaft wall',
        ),
      ],
    );
    final decoded = ProjectDocument.decode(doc.encode());
    expect(decoded.referenceLines, hasLength(1));
    final line = decoded.referenceLines.first;
    expect(line.id, 'rl0');
    expect(line.sheetId, 's1');
    expect(line.label, 'Shaft wall');
    expect(line.pixelLength, closeTo(50, 1e-9));

    // A document without the referenceLines key loads an empty list.
    const bare = ProjectDocument(
      projectName: 'Y',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    expect(ProjectDocument.decode(bare.encode()).referenceLines, isEmpty);
  });

  test('round K: gridlines round-trip; no key when empty; tolerant decode',
      () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [Sheet(id: 's1', name: 'P', sizePx: Size(1000, 800))],
      network: Network(),
      gridLines: [
        GridLine(
            id: 'gl0',
            sheetId: 's1',
            family: GridFamily.column,
            position: 120.5,
            label: 'A'),
        GridLine(
            id: 'gl1',
            sheetId: 's1',
            family: GridFamily.row,
            position: 40,
            label: '1'),
      ],
    );
    final decoded = ProjectDocument.decode(doc.encode());
    expect([
      for (final g in decoded.gridLines)
        '${g.id}/${g.sheetId}/${g.family.name}/${g.position}/${g.label}',
    ], [
      'gl0/s1/column/120.5/A',
      'gl1/s1/row/40.0/1',
    ]);
    // Saving again writes the same bytes.
    expect(decoded.encode(), doc.encode());

    // A grid-free document writes NO key (bytes of an older save unchanged)
    // and loads an empty list.
    const bare = ProjectDocument(
      projectName: 'Y',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    expect(bare.encode().contains('gridLines'), isFalse);
    expect(ProjectDocument.decode(bare.encode()).gridLines, isEmpty);

    // Tolerant decode: malformed entries are dropped, the first id wins.
    final json = jsonDecode(bare.encode()) as Map<String, dynamic>;
    json['gridLines'] = [
      {'id': 'a', 'sheetId': 's1', 'axis': 'col', 'pos': 10, 'label': 'a'},
      {'id': 'a', 'sheetId': 's1', 'axis': 'col', 'pos': 99, 'label': 'Z'},
      'nope',
      {'id': 'b', 'sheetId': 's1', 'axis': 'diag', 'pos': 10, 'label': 'B'},
      {'id': 'c', 'sheetId': 's1', 'axis': 'row', 'pos': '10', 'label': 'B'},
      {'id': 'd', 'sheetId': 's1', 'axis': 'row', 'pos': 10, 'label': "B'"},
      {'id': 'e', 'sheetId': 's1', 'axis': 'row', 'pos': 10},
      {'id': 'f', 'axis': 'row', 'pos': 10, 'label': '1'},
      {'id': 'g', 'sheetId': 's1', 'axis': 'row', 'pos': 20, 'label': '2'},
    ];
    final tolerant = ProjectDocument.decode(jsonEncode(json));
    expect([
      for (final g in tolerant.gridLines) '${g.id}:${g.label}@${g.position}',
    ], [
      'a:A@10.0',
      'g:2@20.0',
    ]);
    // A non-list value is ignored.
    json['gridLines'] = {'x': 1};
    expect(ProjectDocument.decode(jsonEncode(json)).gridLines, isEmpty);
  });

  test('round K: an applied document holds the normalised grid, whatever the '
      'file order', () {
    List<String> applied(List<GridLine> lines) {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final doc = ProjectDocument(
        projectName: 'X',
        floors: const [Floor('G', Length(3))],
        calibrations: const {},
        sheets: const [Sheet(id: 's1', name: 'P', sizePx: Size(1000, 800))],
        network: const Network(),
        gridLines: lines,
      );
      applyDocument(c.read, ProjectDocument.decode(doc.encode()));
      // The grid survives a save of the applied project.
      final saved = ProjectDocument.decode(buildDocument(c.read).encode());
      expect(saved.gridLines.length, c.read(gridLinesProvider).length);
      return [
        for (final g in c.read(gridLinesProvider))
          '${g.family.name}:${g.label}@${g.position}',
      ];
    }

    const lines = [
      GridLine(
          id: 'g1',
          sheetId: 's1',
          family: GridFamily.column,
          position: 400,
          label: 'B'),
      GridLine(
          id: 'g2',
          sheetId: 's1',
          family: GridFamily.column,
          position: 100,
          label: 'A'),
      // Coincident with A (0.5 px), a duplicate label, and outside the sheet
      // (width 1000 allows up to 1100): all three are dropped on load.
      GridLine(
          id: 'g3',
          sheetId: 's1',
          family: GridFamily.column,
          position: 100.5,
          label: 'C'),
      GridLine(
          id: 'g4',
          sheetId: 's1',
          family: GridFamily.column,
          position: 700,
          label: 'A'),
      GridLine(
          id: 'g5',
          sheetId: 's1',
          family: GridFamily.column,
          position: 1500,
          label: 'E'),
      GridLine(
          id: 'g6',
          sheetId: 's1',
          family: GridFamily.row,
          position: 60,
          label: '1'),
    ];
    final expected = ['column:A@100.0', 'column:B@400.0', 'row:1@60.0'];
    expect(applied(lines), expected);
    expect(applied(lines.reversed.toList()), expected);
  });

  test('diffuser face size round-trips on a node; absent ⇒ null', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [Sheet(id: 's1', name: 'P', sizePx: Size(100, 100))],
      network: Network(nodes: [
        NetNode(
          id: 'd',
          sheetId: 's1',
          x: 0,
          y: 0,
          floorIndex: 0,
          role: NodeRole.fixture,
          component: NodeComponent.supplyDiffuser,
          airflow: FlowRate(0.05),
          faceWidthMm: 450,
          faceHeightMm: 300,
        ),
        NetNode(id: 'p', sheetId: 's1', x: 9, y: 0, floorIndex: 0),
      ]),
    );
    final decoded = ProjectDocument.decode(doc.encode());
    final d = decoded.network.nodeById('d')!;
    expect(d.faceWidthMm, 450);
    expect(d.faceHeightMm, 300);
    // A node without a chosen face decodes to null (byte-identical default).
    expect(decoded.network.nodeById('p')!.faceWidthMm, isNull);
    expect(decoded.network.nodeById('p')!.faceHeightMm, isNull);
  });

  test('per-segment pipe/duct product + size override round-trip', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [Sheet(id: 's1', name: 'P', sizePx: Size(100, 100))],
      network: Network(
        nodes: [
          NetNode(id: 'a', sheetId: 's1', x: 0, y: 0, floorIndex: 0),
          NetNode(id: 'b', sheetId: 's1', x: 9, y: 0, floorIndex: 0),
          NetNode(id: 'c', sheetId: 's1', x: 18, y: 0, floorIndex: 0),
          NetNode(id: 'd', sheetId: 's1', x: 27, y: 0, floorIndex: 0),
        ],
        edges: [
          // Pipe with material + manual size override.
          NetEdge(
            id: 'e0',
            fromId: 'a',
            toId: 'b',
            service: ServiceType.coldWater,
            pipeProduct: PipeProduct.pprPn16,
            sizeOverride: Diameter(0.05), // 50 mm
          ),
          // Duct with a duct product.
          NetEdge(
            id: 'e1',
            fromId: 'b',
            toId: 'c',
            service: ServiceType.duct,
            ductProduct: DuctProduct.bjls,
          ),
          // A plain edge keeps its fields null.
          NetEdge(id: 'e2', fromId: 'c', toId: 'd', service: ServiceType.vent),
        ],
      ),
    );

    final decoded = ProjectDocument.decode(doc.encode());
    final e0 = decoded.network.edges[0];
    final e1 = decoded.network.edges[1];
    final e2 = decoded.network.edges[2];
    expect(e0.pipeProduct, PipeProduct.pprPn16);
    expect(e0.sizeOverride?.inMillimeters, closeTo(50, 1e-9));
    expect(e0.ductProduct, isNull);
    expect(e1.ductProduct, DuctProduct.bjls);
    expect(e1.pipeProduct, isNull);
    expect(e1.sizeOverride, isNull);
    expect(e2.pipeProduct, isNull);
    expect(e2.ductProduct, isNull);
    expect(e2.sizeOverride, isNull);
  });

  test('an edge with no material/override fields loads them as null', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [Sheet(id: 's1', name: 'P', sizePx: Size(100, 100))],
      network: Network(
        nodes: [
          NetNode(id: 'a', sheetId: 's1', x: 0, y: 0, floorIndex: 0),
          NetNode(id: 'b', sheetId: 's1', x: 9, y: 0, floorIndex: 0),
        ],
        edges: [
          NetEdge(id: 'e', fromId: 'a', toId: 'b', service: ServiceType.duct),
        ],
      ),
    );
    // An old file omits the keys entirely → tolerant null load.
    final json = doc.toJson();
    final edge = (json['network'] as Map)['edges'] as List;
    expect((edge.single as Map).containsKey('pipe_product'), isFalse);
    expect((edge.single as Map).containsKey('size_override_mm'), isFalse);
    final decoded = ProjectDocument.fromJson(json);
    final e = decoded.network.edges.single;
    expect(e.pipeProduct, isNull);
    expect(e.ductProduct, isNull);
    expect(e.sizeOverride, isNull);
  });

  test('a file with no settings block loads provider defaults', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    final json = doc.toJson()..remove('settings');
    final s = ProjectDocument.fromJson(json).settings;
    expect(s.occupancy, Occupancy.private);
    expect(s.upfeed, isFalse);
    expect(s.ductShape, DuctShape.round);
    expect(s.ductMethod, DuctSizingMethod.velocity);
    expect(s.rainfallMmPerHr, 200);
    expect(s.runoffCoefficientStorm, 0.9); // kDefaultRunoffCoefficient
    expect(s.fireHazard, FireHazardClass.ordinaryHazard1);
    expect(s.brightness, Brightness.dark);
  });

  test('tolerates a missing version (defaults to current)', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    final json = doc.toJson()..remove('version');
    expect(ProjectDocument.fromJson(json).version, ProjectDocument.currentVersion);
  });

  test('unknown enum values fall back instead of throwing (forward compat)', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [Sheet(id: 's1', name: 'P', sizePx: Size(100, 100))],
      network: Network(
        nodes: [
          NetNode(id: 'a', sheetId: 's1', x: 0, y: 0, floorIndex: 0),
          NetNode(id: 'b', sheetId: 's1', x: 9, y: 0, floorIndex: 0),
        ],
        edges: [
          NetEdge(id: 'e', fromId: 'a', toId: 'b', service: ServiceType.duct),
        ],
      ),
    );
    final json = doc.toJson();
    // Simulate a newer build's unknown enum names.
    (json['network']['edges'][0] as Map)['service'] = 'plasmaConduit';
    (json['network']['nodes'][0] as Map)['role'] = 'antigravity';
    final decoded = ProjectDocument.fromJson(json);
    expect(decoded.network.edges[0].service, ServiceType.coldWater); // fallback
    expect(decoded.network.nodes[0].role, NodeRole.main); // fallback
  });

  test('a newer file version is rejected with a clear message', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    final json = doc.toJson()..['version'] = ProjectDocument.currentVersion + 1;
    expect(
      () => ProjectDocument.fromJson(json),
      throwsA(isA<ProjectDocumentException>()),
    );
  });

  test('malformed JSON / wrong shape throws ProjectDocumentException', () {
    expect(() => ProjectDocument.decode('}{ not json'),
        throwsA(isA<ProjectDocumentException>()));
    expect(() => ProjectDocument.decode('[1,2,3]'),
        throwsA(isA<ProjectDocumentException>()));
    expect(() => ProjectDocument.decode('{"hello":"world"}'),
        throwsA(isA<ProjectDocumentException>()));
  });

  test('v2 electrical sub-model round-trips through encode/decode', () {
    const doc = ProjectDocument(
      projectName: 'Tower E',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      electrical: ElectricalProject(
        id: 'ep1',
        name: 'Building electrical',
        earthingSystem: EarthingSystem.tt,
        panels: [
          ElectricalPanel(
            id: 'mdp',
            name: 'Main Distribution',
            tag: 'MDP',
            system: ElectricalSystem.threePhase,
            voltage: Voltage(400),
            ambientTempC: 35,
            installMethod: CableInstallMethod.tray,
            insulation: ConductorInsulation.xlpe,
            material: ConductorMaterial.copper,
            groupingCount: 3,
            diversityFactor: 0.8,
            occupancy: 'office',
            sourceType: PanelSource.utility,
            circuits: [
              ElectricalCircuit(
                id: 'c1',
                name: 'Lighting',
                role: CircuitRole.branch,
                loadW: 3600,
                cosPhi: 0.9,
                length: Length(25),
                loadKind: LoadKind.lighting,
                isLighting: true,
                phases: 1,
                phaseOverride: PhaseLine.l2,
                breakerOverrideA: Current(16),
              ),
              ElectricalCircuit(
                id: 'c2',
                name: 'Feeder to SP-1',
                role: CircuitRole.branch,
                loadKind: LoadKind.feeder,
                length: Length(40),
                feedsPanelId: 'sp1',
                sourceEquipmentId: 'pump-101',
                flaOverrideA: Current(22.5),
                busbarBreakBefore: true,
              ),
            ],
          ),
          ElectricalPanel(
            id: 'sp1',
            name: 'Sub Panel 1',
            tag: 'SP-1',
            system: ElectricalSystem.singlePhase,
            voltage: Voltage(220),
            sourceType: PanelSource.feeder,
            fedByCircuitId: 'c2',
          ),
        ],
      ),
    );

    final decoded = ProjectDocument.decode(doc.encode());
    expect(decoded.version, ProjectDocument.currentVersion);
    expect(decoded.version, 2);

    final e = decoded.electrical;
    expect(e, isNotNull);
    expect(e!.id, 'ep1');
    expect(e.name, 'Building electrical');
    expect(e.earthingSystem, EarthingSystem.tt);
    expect(e.panels.length, 2);

    final mdp = e.panels[0];
    expect(mdp.id, 'mdp');
    expect(mdp.tag, 'MDP');
    expect(mdp.system, ElectricalSystem.threePhase);
    expect(mdp.voltage.volts, 400);
    expect(mdp.ambientTempC, 35);
    expect(mdp.installMethod, CableInstallMethod.tray);
    expect(mdp.insulation, ConductorInsulation.xlpe);
    expect(mdp.material, ConductorMaterial.copper);
    expect(mdp.groupingCount, 3);
    expect(mdp.diversityFactor, 0.8);
    expect(mdp.occupancy, 'office');
    expect(mdp.sourceType, PanelSource.utility);
    expect(mdp.circuits.length, 2);

    final c1 = mdp.circuits[0];
    expect(c1.id, 'c1');
    expect(c1.loadW, 3600);
    expect(c1.cosPhi, 0.9);
    expect(c1.length.meters, 25);
    expect(c1.loadKind, LoadKind.lighting);
    expect(c1.isLighting, isTrue);
    expect(c1.phases, 1);
    expect(c1.phaseOverride, PhaseLine.l2);
    expect(c1.breakerOverrideA?.amperes, 16);

    final c2 = mdp.circuits[1];
    expect(c2.loadKind, LoadKind.feeder);
    expect(c2.isFeeder, isTrue);
    expect(c2.length.meters, 40);
    expect(c2.feedsPanelId, 'sp1');
    expect(c2.sourceEquipmentId, 'pump-101');
    expect(c2.flaOverrideA?.amperes, 22.5);
    expect(c2.busbarBreakBefore, isTrue);
    // Optional fields not set stay null.
    expect(c2.motorKw, isNull);
    expect(c2.phaseOverride, isNull);

    final sp1 = e.panels[1];
    expect(sp1.system, ElectricalSystem.singlePhase);
    expect(sp1.voltage.volts, 220);
    expect(sp1.sourceType, PanelSource.feeder);
    expect(sp1.fedByCircuitId, 'c2');
    expect(sp1.circuits, isEmpty);
  });

  test('v2 electrical advanced fields (sources, sites, panel/circuit flags) '
      'round-trip through encode/decode', () {
    const doc = ProjectDocument(
      projectName: 'Tower A8',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      electrical: ElectricalProject(
        id: 'ep2',
        name: 'Advanced electrical',
        earthingSystem: EarthingSystem.tnS,
        dualTransformer: true,
        occupancy: 'commercial',
        soilResistivityOhmM: 120,
        groundFlashDensity: 11,
        externalLps: true,
        overheadSupply: true,
        buildingLengthM: 45,
        buildingWidthM: 28,
        buildingHeightM: 22,
        sources: ElectricalSources(
          generator: GeneratorSource(
            kva: ApparentPower(200000),
            backupFraction: 0.5,
            mode: GeneratorMode.prime,
            transfer: GeneratorTransfer.manual,
          ),
          solar: SolarSource(panelWp: 600, panels: 40, dcAcRatio: 1.3),
          battery: BatterySource(
            chemistry: BatteryChemistry.leadAcid,
            autonomyHours: 3,
          ),
          hybridInverter: true,
        ),
        panels: [
          ElectricalPanel(
            id: 'mdp',
            name: 'MDP',
            voltage: Voltage(400),
            essential: true,
            upsBacked: true,
            submeter: true,
            heatW: Power(450),
            circuits: [
              ElectricalCircuit(
                id: 'c1',
                name: 'Chiller',
                loadKind: LoadKind.hvac,
                motorKw: 22,
                length: Length(30),
                starterType: StarterType.softStarter,
              ),
            ],
          ),
        ],
      ),
    );

    final decoded = ProjectDocument.decode(doc.encode());
    final e = decoded.electrical;
    expect(e, isNotNull);
    expect(e!.dualTransformer, isTrue);
    expect(e.occupancy, 'commercial');
    expect(e.soilResistivityOhmM, 120);
    expect(e.groundFlashDensity, 11);
    expect(e.externalLps, isTrue);
    expect(e.overheadSupply, isTrue);
    expect(e.buildingLengthM, 45);
    expect(e.buildingWidthM, 28);
    expect(e.buildingHeightM, 22);

    final s = e.sources;
    expect(s, isNotNull);
    expect(s!.generator!.kva!.voltAmperes, 200000);
    expect(s.generator!.backupFraction, 0.5);
    expect(s.generator!.mode, GeneratorMode.prime);
    expect(s.generator!.transfer, GeneratorTransfer.manual);
    expect(s.solar!.panelWp, 600);
    expect(s.solar!.panels, 40);
    expect(s.solar!.dcAcRatio, 1.3);
    expect(s.battery!.chemistry, BatteryChemistry.leadAcid);
    expect(s.battery!.autonomyHours, 3);
    expect(s.hybridInverter, isTrue);

    final mdp = e.panels.single;
    expect(mdp.essential, isTrue);
    expect(mdp.upsBacked, isTrue);
    expect(mdp.submeter, isTrue);
    expect(mdp.heatW!.watts, 450);
    expect(mdp.circuits.single.starterType, StarterType.softStarter);
  });

  test('a v1 file (no electrical key) loads with electrical == null', () {
    final v1Json = <String, dynamic>{
      'version': 1,
      'project': {
        'name': 'Legacy',
        'floors': [
          {'name': 'G', 'height_m': 3.0},
        ],
        'calibrations': <String, dynamic>{},
      },
      'sheets': <dynamic>[],
      'network': {'nodes': <dynamic>[], 'edges': <dynamic>[]},
    };
    final decoded = ProjectDocument.fromJson(v1Json);
    expect(decoded.version, 1);
    expect(decoded.projectName, 'Legacy');
    expect(decoded.electrical, isNull);
    // J1: absent on an older file ⇒ no stale flags (tolerant).
    expect(decoded.staleCalibrations, isEmpty);
  });

  test('fixture library + a node referencing it survive encode/decode', () {
    const doc = ProjectDocument(
      projectName: 'Custom fixtures',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [Sheet(id: 's1', name: 'P', sizePx: Size(100, 100))],
      network: Network(
        nodes: [
          NetNode(id: 'a', sheetId: 's1', x: 0, y: 0, floorIndex: 0),
          NetNode(
            id: 'b',
            sheetId: 's1',
            x: 10,
            y: 0,
            floorIndex: 0,
            role: NodeRole.fixture,
            customFixtureId: 'cf-bidet',
          ),
        ],
        edges: [
          NetEdge(id: 'e', fromId: 'a', toId: 'b', service: ServiceType.coldWater),
        ],
      ),
      settings: DesignSettings(
        fixtureLibrary: [
          CustomFixture(
            id: 'cf-bidet',
            name: 'Bidet',
            supplyUnits: 1.5,
            drainageUnits: 0.5,
            defaultMountingHeight: Length(0.4),
            isFlushValve: false,
          ),
          CustomFixture(
            id: 'cf-flushvalve',
            name: 'Squat WC (valve)',
            supplyUnits: 8,
            drainageUnits: 6,
            isFlushValve: true,
          ),
        ],
      ),
    );

    final decoded = ProjectDocument.decode(doc.encode());
    final lib = decoded.settings.fixtureLibrary;
    expect(lib.length, 2);
    expect(lib[0].id, 'cf-bidet');
    expect(lib[0].supplyUnits, 1.5);
    expect(lib[0].drainageUnits, 0.5);
    expect(lib[0].defaultMountingHeight!.meters, 0.4);
    expect(lib[1].isFlushValve, isTrue);
    // The node keeps its custom-fixture reference.
    expect(decoded.network.nodes[1].customFixtureId, 'cf-bidet');
  });

  test('an old file (no fixtureLibrary, no customFixtureId) loads tolerantly',
      () {
    const doc = ProjectDocument(
      projectName: 'Legacy',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [Sheet(id: 's1', name: 'P', sizePx: Size(100, 100))],
      network: Network(
        nodes: [
          NetNode(id: 'a', sheetId: 's1', x: 0, y: 0, floorIndex: 0),
        ],
      ),
    );
    final json = doc.toJson();
    // Old files have neither the settings key nor a node customFixtureId.
    (json['settings'] as Map).remove('fixtureLibrary');
    expect((json['network']['nodes'][0] as Map).containsKey('customFixtureId'),
        isFalse);
    final decoded = ProjectDocument.fromJson(json);
    expect(decoded.settings.fixtureLibrary, isEmpty);
    expect(decoded.network.nodes.single.customFixtureId, isNull);
  });

  test('a corrupt fixture-library entry is dropped, good ones kept', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      settings: DesignSettings(
        fixtureLibrary: [CustomFixture(id: 'ok', name: 'Good', supplyUnits: 2)],
      ),
    );
    final json = doc.toJson();
    // Replace the library list with one carrying the good entry + malformed
    // entries (no id, and a non-map) — a real file could be hand-edited.
    final good = (json['settings']['fixtureLibrary'] as List).single;
    json['settings']['fixtureLibrary'] = <dynamic>[
      good,
      {'name': 'no id'},
      'garbage',
    ];
    final decoded = ProjectDocument.fromJson(json);
    expect(decoded.settings.fixtureLibrary.length, 1);
    expect(decoded.settings.fixtureLibrary.single.id, 'ok');
  });

  test('B8: the AI key is machine-local — not written to the file, but still '
      'read for one-time migration', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      settings: DesignSettings(
        anthropicApiKey: 'sk-ant-SECRET',
        aiModel: 'claude-sonnet-4-6',
      ),
    );
    final json = doc.toJson();
    // The secret key is NEVER persisted into the shareable project file...
    expect((json['settings'] as Map).containsKey('anthropicApiKey'), isFalse);
    // ...while the non-secret model + provider still round-trip.
    expect((json['settings'] as Map)['aiModel'], 'claude-sonnet-4-6');
    // An untouched encode/decode leaves the key empty (it lives machine-local).
    expect(ProjectDocument.decode(doc.encode()).settings.anthropicApiKey, '');
    // A LEGACY file that DOES carry the key still decodes it (migration read).
    final legacy = doc.toJson();
    (legacy['settings'] as Map)['anthropicApiKey'] = 'sk-ant-LEGACY';
    expect(
        ProjectDocument.fromJson(legacy).settings.anthropicApiKey,
        'sk-ant-LEGACY');
  });

  test('document control round-trips (identity fields + revision history)',
      () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      settings: DesignSettings(
        documentNumber: 'M-101',
        revisionTag: 'B',
        clientName: 'PT Contoh',
        preparedBy: 'A. Engineer',
        checkedBy: 'B. Checker',
        approvedBy: 'C. Approver',
        revisions: [
          Revision('2026-01-10', 'Issued for construction'),
          Revision('2026-03-02', 'Revised per client comments'),
        ],
      ),
    );
    final decoded = ProjectDocument.decode(doc.encode());
    final s = decoded.settings;
    expect(s.documentNumber, 'M-101');
    expect(s.revisionTag, 'B');
    expect(s.clientName, 'PT Contoh');
    expect(s.preparedBy, 'A. Engineer');
    expect(s.checkedBy, 'B. Checker');
    expect(s.approvedBy, 'C. Approver');
    expect(s.revisions, hasLength(2));
    expect(s.revisions[0].date, '2026-01-10');
    expect(s.revisions[0].description, 'Issued for construction');
    expect(s.revisions[1].date, '2026-03-02');
    expect(s.revisions[1].description, 'Revised per client comments');
  });

  test('a document without document-control fields decodes to defaults', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    // An old file omits the document-control keys entirely (no 'settings'
    // remove needed — the default DesignSettings already leaves them unset).
    final json = doc.toJson();
    final settingsJson = json['settings'] as Map;
    for (final key in [
      'documentNumber',
      'revisionTag',
      'clientName',
      'preparedBy',
      'checkedBy',
      'approvedBy',
      'revisions',
    ]) {
      expect(settingsJson.containsKey(key), isFalse);
    }
    final decoded = ProjectDocument.fromJson(json).settings;
    expect(decoded.documentNumber, isNull);
    expect(decoded.revisionTag, isNull);
    expect(decoded.clientName, isNull);
    expect(decoded.preparedBy, isNull);
    expect(decoded.checkedBy, isNull);
    expect(decoded.approvedBy, isNull);
    expect(decoded.revisions, isEmpty);
  });

  test(
      'an untouched project (no document-control fields set) encodes '
      'byte-identically to a document explicitly constructed the same way',
      () {
    const withDefaults = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    const explicit = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      settings: DesignSettings(),
    );
    expect(withDefaults.encode(), explicit.encode());
    // And the settings block itself carries none of the new keys.
    final settingsJson = withDefaults.toJson()['settings'] as Map;
    expect(
      settingsJson.keys.toSet().intersection({
        'documentNumber',
        'revisionTag',
        'clientName',
        'preparedBy',
        'checkedBy',
        'approvedBy',
        'revisions',
      }),
      isEmpty,
    );
  });

  test('saved assemblies (E5) round-trip through encode/decode', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [Sheet(id: 's1', name: 'P', sizePx: Size(100, 100))],
      network: Network(),
      settings: DesignSettings(
        savedAssemblies: [
          SavedAssembly(
            id: 'asm-0',
            name: 'WC group',
            nodes: [
              NetNode(
                id: 'n0',
                sheetId: 's1',
                x: 10,
                y: 20,
                floorIndex: 0,
                role: NodeRole.fixture,
                fixture: PlumbingFixture.waterClosetFlushValve,
              ),
              NetNode(id: 'n1', sheetId: 's1', x: 40, y: 20, floorIndex: 0),
            ],
            edges: [
              NetEdge(
                id: 'e0',
                fromId: 'n0',
                toId: 'n1',
                service: ServiceType.coldWater,
                pipeProduct: PipeProduct.pprPn16,
                sizeOverride: Diameter(0.025), // 25 mm
              ),
            ],
          ),
        ],
      ),
    );

    final decoded = ProjectDocument.decode(doc.encode());
    final blocks = decoded.settings.savedAssemblies;
    expect(blocks, hasLength(1));
    final b = blocks.single;
    expect(b.id, 'asm-0');
    expect(b.name, 'WC group');
    // Nodes/edges use the SAME network serialization as the drawn network, so
    // every field round-trips (proving the shared helpers).
    expect(b.nodes, hasLength(2));
    expect(b.nodes[0].role, NodeRole.fixture);
    expect(b.nodes[0].fixture, PlumbingFixture.waterClosetFlushValve);
    expect(b.nodes[0].x, 10);
    expect(b.edges, hasLength(1));
    expect(b.edges[0].pipeProduct, PipeProduct.pprPn16);
    expect(b.edges[0].sizeOverride?.inMillimeters, closeTo(25, 1e-9));
  });

  test('an untouched project carries no savedAssemblies key (byte-identical)',
      () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    final settingsJson = doc.toJson()['settings'] as Map;
    expect(settingsJson.containsKey('savedAssemblies'), isFalse);
    // A file with no savedAssemblies key loads an empty list.
    expect(ProjectDocument.fromJson(doc.toJson()).settings.savedAssemblies,
        isEmpty);
  });

  test('mepDutyFeed (G1): default off is omitted; on round-trips', () {
    const off = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    // Default off ⇒ the key is omitted (byte-identical) and decodes back to off.
    expect((off.toJson()['settings'] as Map).containsKey('mepDutyFeed'), isFalse);
    expect(ProjectDocument.fromJson(off.toJson()).settings.mepDutyFeedEnabled,
        isFalse);
    // Enabled ⇒ the key is written and survives the round-trip.
    const on = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      settings: DesignSettings(mepDutyFeedEnabled: true),
    );
    expect((on.toJson()['settings'] as Map)['mepDutyFeed'], isTrue);
    expect(ProjectDocument.fromJson(on.toJson()).settings.mepDutyFeedEnabled,
        isTrue);
  });

  test('J1: staleCalibrations — empty is omitted (byte-identical); '
      'non-empty round-trips', () {
    const empty = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    final projectJson = empty.toJson()['project'] as Map;
    expect(projectJson.containsKey('staleCalibrations'), isFalse);
    expect(ProjectDocument.fromJson(empty.toJson()).staleCalibrations, isEmpty);

    const flagged = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {'s1': ScaleCalibration(0.02)},
      staleCalibrations: {'s1'},
      sheets: [],
      network: Network(),
    );
    expect((flagged.toJson()['project'] as Map)['staleCalibrations'], ['s1']);
    expect(ProjectDocument.fromJson(flagged.toJson()).staleCalibrations,
        {'s1'});
  });

  test(
      'N23: equipment model/spec overrides round-trip; empty ⇒ byte-identical',
      () {
    const empty = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    // An untouched project carries no key at all (byte-identical .mechx).
    final emptySettingsJson = empty.toJson()['settings'] as Map;
    expect(emptySettingsJson.containsKey('equipmentModelSpecs'), isFalse);
    expect(ProjectDocument.fromJson(empty.toJson())
        .settings
        .equipmentModelSpecs, isEmpty);

    const populated = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      settings: DesignSettings(equipmentModelSpecs: {
        'P-01': 'Grundfos CR 15-4',
        'AHU-01': 'Daikin FXAQ25AVM',
      }),
    );
    final decoded = ProjectDocument.decode(populated.encode());
    expect(decoded.settings.equipmentModelSpecs, {
      'P-01': 'Grundfos CR 15-4',
      'AHU-01': 'Daikin FXAQ25AVM',
    });
  });

  test(
      'N23: a corrupt equipment model/spec entry (non-string value/blank) is '
      'dropped, good ones kept', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      settings: DesignSettings(equipmentModelSpecs: {'P-01': 'Good pump'}),
    );
    final json = doc.toJson();
    json['settings']['equipmentModelSpecs'] = <String, dynamic>{
      'P-01': 'Good pump',
      'F-01': '', // blank ⇒ dropped
      'AHU-01': 42, // non-string value ⇒ dropped
    };
    final decoded = ProjectDocument.fromJson(json);
    expect(decoded.settings.equipmentModelSpecs, {'P-01': 'Good pump'});
  });

  test('a corrupt saved-assembly entry is dropped, good ones kept', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      settings: DesignSettings(
        savedAssemblies: [
          SavedAssembly(id: 'asm-0', name: 'Good'),
        ],
      ),
    );
    final json = doc.toJson();
    final good = (json['settings']['savedAssemblies'] as List).single;
    json['settings']['savedAssemblies'] = <dynamic>[
      good,
      {'name': 'no id'}, // missing id ⇒ dropped
      'garbage', // non-map ⇒ dropped
    ];
    final decoded = ProjectDocument.fromJson(json);
    expect(decoded.settings.savedAssemblies, hasLength(1));
    expect(decoded.settings.savedAssemblies.single.id, 'asm-0');
  });

  test('a v3 (newer) file is rejected with ProjectDocumentException', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    final json = doc.toJson()..['version'] = 3;
    expect(
      () => ProjectDocument.fromJson(json),
      throwsA(isA<ProjectDocumentException>()),
    );
  });

  test('I4: acknowledged advisories + audit metadata round-trip; empty ⇒ '
      'byte-identical', () {
    const empty = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    // An untouched project carries no key (byte-identical .mechx).
    expect((empty.toJson()['settings'] as Map).containsKey('acknowledgedIssues'),
        isFalse);
    expect(ProjectDocument.fromJson(empty.toJson()).settings.acknowledgedIssues,
        isEmpty);

    const populated = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      settings: DesignSettings(acknowledgedIssues: [
        IssueAck(
            key: 'verify:SNI 03-7065-2005 — max supply velocity',
            author: 'LD',
            note: 'accepted per client memo',
            date: '2026-07-06'),
        // A metadata-less ack (only a key) is valid too.
        IssueAck(key: 'drainage-slope drainage-slope|s1||e2|'),
      ]),
    );
    final decoded = ProjectDocument.decode(populated.encode());
    expect(decoded.settings.acknowledgedIssues, hasLength(2));
    final first = decoded.settings.acknowledgedIssues.first;
    expect(first.key, 'verify:SNI 03-7065-2005 — max supply velocity');
    expect(first.author, 'LD');
    expect(first.note, 'accepted per client memo');
    expect(first.date, '2026-07-06');
    final second = decoded.settings.acknowledgedIssues[1];
    expect(second.author, isEmpty);
    expect(second.note, isEmpty);
    expect(second.date, isEmpty);
  });

  test('I4: a pre-I4 file (bare acknowledgedIssueKeys string list) loads with '
      'blank audit fields', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
    );
    final json = doc.toJson();
    // Inject the legacy shape the new field supersedes.
    (json['settings'] as Map)['acknowledgedIssueKeys'] = <String>[
      'verify:x ',
      'legionella ',
    ];
    final decoded = ProjectDocument.fromJson(json);
    expect(decoded.settings.acknowledgedIssues, hasLength(2));
    expect(decoded.settings.acknowledgedIssues.first.key, 'verify:x ');
    expect(decoded.settings.acknowledgedIssues.first.author, isEmpty);
  });
}
