/// Consultant-draft round E (2026-11-28) — the unplaced list is off the
/// issued electrical layout.
///
/// * The PDF / DXF layout print no 'BELUM DITEMPATKAN' list; the data keeps
///   [ElectricalPlanData.unplaced] (round24 / round46 / electrical_plan_export
///   still assert it), so the list has NO effect on the issued bytes.
/// * Every off-sheet feeder still prints its own text on its riser mark.
/// * [electricalPlacementDefects] reports the same items as typed defects,
///   counted as `buildElectricalPlanData` counts them, order-independent.
library;

import 'dart:convert';

import 'package:mechx_engine/electrical/connectivity.dart';
import 'package:mechx_engine/electrical/geo_length.dart';
import 'package:mechx_engine/electrical/load_kind.dart';
import 'package:mechx_engine/electrical/model.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/electrical_plan_export.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

const _building = BuildingLevels([
  Floor('Ground', Length(4.0)),
  Floor('Level 1', Length(3.5)),
]);
const _calib = {'s0': ScaleCalibration(0.02), 's1': ScaleCalibration(0.02)};

LayoutPos _at(double x, double y, {String s = 's0', int f = 0}) =>
    LayoutPos(sheetId: s, floorIndex: f, x: x, y: y);

/// MDP placed on the ground plan feeding LP-1 (placed, same sheet), LP-2
/// (placed on floor 1 — an off-sheet feeder from the ground) and LP-3
/// (placed nowhere); MDP has one placed and two unplaced loads, LP-1 one
/// unplaced load.
ElectricalProject _project() => ElectricalProject(
      id: 'p',
      name: 'Contoh',
      panels: [
        ElectricalPanel(
          id: 'MDP',
          name: 'MDP',
          tag: 'MDP',
          layoutPos: _at(100, 100),
          circuits: [
            const ElectricalCircuit(
                id: 'f1',
                name: 'Feeder LP-1',
                loadKind: LoadKind.feeder,
                feedsPanelId: 'LP1'),
            const ElectricalCircuit(
                id: 'f2',
                name: 'Feeder LP-2',
                loadKind: LoadKind.feeder,
                feedsPanelId: 'LP2'),
            const ElectricalCircuit(
                id: 'f3',
                name: 'Feeder LP-3',
                loadKind: LoadKind.feeder,
                feedsPanelId: 'LP3'),
            ElectricalCircuit(
                id: 'g',
                name: 'General power',
                loadKind: LoadKind.general,
                loadW: 3000,
                loadPos: _at(400, 100)),
            const ElectricalCircuit(
                id: 'u1',
                name: 'Socket 1',
                loadKind: LoadKind.socket,
                loadW: 1000),
            const ElectricalCircuit(
                id: 'u2',
                name: 'Socket 2',
                loadKind: LoadKind.socket,
                loadW: 1000),
          ],
        ),
        ElectricalPanel(
          id: 'LP1',
          name: 'LP-1',
          tag: 'LP-1',
          sourceType: PanelSource.feeder,
          fedByCircuitId: 'f1',
          layoutPos: _at(100, 400),
          circuits: const [
            ElectricalCircuit(
                id: 'l1',
                name: 'Lighting',
                loadKind: LoadKind.lighting,
                isLighting: true,
                loadW: 800),
          ],
        ),
        ElectricalPanel(
          id: 'LP2',
          name: 'LP-2',
          tag: 'LP-2',
          sourceType: PanelSource.feeder,
          fedByCircuitId: 'f2',
          layoutPos: _at(100, 100, s: 's1', f: 1),
        ),
        const ElectricalPanel(
          id: 'LP3',
          name: 'LP-3',
          tag: 'LP-3',
          sourceType: PanelSource.feeder,
          fedByCircuitId: 'f3',
        ),
      ],
    );

const _chrome = DrawingChrome(
  clientName: 'PT Contoh',
  drawingNumber: 'E-101',
  revisionNumber: 'Rev. 0',
  dateString: '2026-11-28',
  sheetIndex: 1,
  sheetTotal: 2,
);

String _pdf(ElectricalPlanData d, {DrawingChrome? chrome, double? mpp}) =>
    latin1.decode(electricalPlanToPdf(
        data: d,
        projectName: 'Contoh',
        sheetName: 'Ground',
        dateString: '2026-11-28',
        chrome: chrome,
        metersPerPixel: mpp));

String _dxf(ElectricalPlanData d, {DrawingChrome? chrome, double? mpp}) =>
    electricalPlanToDxf(
        data: d,
        projectName: 'Contoh',
        sheetName: 'Ground',
        chrome: chrome,
        metersPerPixel: mpp);

ElectricalPlanData _without(ElectricalPlanData d) =>
    ElectricalPlanData(nodes: d.nodes, routes: d.routes, risers: d.risers);

void main() {
  final data = buildElectricalPlanData(
    project: _project(),
    sheetId: 's0',
    floorIndex: 0,
    calibrations: _calib,
    building: _building,
  );

  group('the issued layout prints no unplaced list', () {
    test('the data still carries the list (kept, not drawn)', () {
      expect(data.unplaced, contains('Panel LP-3 (belum ditempatkan)'));
      expect(data.unplaced,
          contains('3 beban belum ditempatkan (panel di lembar ini)'));
      expect(data.unplaced.where((u) => u.startsWith('Feeder ')), isNotEmpty);
    });

    for (final chrome in [null, _chrome]) {
      for (final mpp in [null, 0.02]) {
        final tag = 'chrome=${chrome != null} mpp=$mpp';
        test('PDF + DXF: no BELUM DITEMPATKAN ($tag)', () {
          for (final out in [
            _pdf(data, chrome: chrome, mpp: mpp),
            _dxf(data, chrome: chrome, mpp: mpp),
          ]) {
            expect(out, isNot(contains('BELUM DITEMPATKAN')));
            expect(out, isNot(contains('belum ditempatkan')));
            expect(out, isNot(contains('(lembar lain)')));
          }
        });
        test('the list has no effect on the bytes ($tag)', () {
          expect(_pdf(data, chrome: chrome, mpp: mpp),
              _pdf(_without(data), chrome: chrome, mpp: mpp));
          expect(_dxf(data, chrome: chrome, mpp: mpp),
              _dxf(_without(data), chrome: chrome, mpp: mpp));
        });
      }
    }

    test('every off-sheet feeder prints its text on its riser mark', () {
      // The ground plan's LP-2 feeder is off-sheet (LP-2 on floor 1); the
      // list used to repeat it as 'Feeder ke LP-2 ... (lembar lain)'.
      expect(data.risers, hasLength(1));
      final pdf = _pdf(data, mpp: 0.02), dxf = _dxf(data, mpp: 0.02);
      for (final r in data.risers) {
        // The mark's own text (it may wrap over lines): 'ke LP-2 ...'.
        expect(r.text, startsWith('ke LP-2'));
        expect(pdf, contains('ke LP-2'));
        expect(dxf, contains('ke LP-2'));
      }
    });
  });

  group('electricalPlacementDefects', () {
    test('nothing placed anywhere: no defects (layout not started)', () {
      final bare = ElectricalProject(panels: [
        for (final p in _project().panels)
          ElectricalPanel(
            id: p.id,
            name: p.name,
            circuits: [
              for (final c in p.circuits)
                ElectricalCircuit(
                    id: c.id,
                    name: c.name,
                    loadKind: c.loadKind,
                    feedsPanelId: c.feedsPanelId),
            ],
          ),
      ]);
      expect(electricalPlacementDefects(bare), isEmpty);
      expect(electricalPlacementDefects(const ElectricalProject()), isEmpty);
    });

    test('an unplaced panel and unplaced loads, per board', () {
      expect(electricalPlacementDefects(_project()), const [
        ElectricalPlacementDefect(
            panelId: 'LP1', panelUnplaced: false, unplacedLoadCount: 1),
        ElectricalPlacementDefect(
            panelId: 'LP3', panelUnplaced: true, unplacedLoadCount: 0),
        ElectricalPlacementDefect(
            panelId: 'MDP', panelUnplaced: false, unplacedLoadCount: 2),
      ]);
    });

    test('a placed load alone starts the layout (loads counted)', () {
      final p = ElectricalProject(panels: [
        ElectricalPanel(id: 'DB', name: 'DB', circuits: [
          ElectricalCircuit(id: 'a', name: 'A', loadPos: _at(1, 1)),
          const ElectricalCircuit(id: 'b', name: 'B'),
        ]),
      ]);
      expect(electricalPlacementDefects(p), const [
        ElectricalPlacementDefect(
            panelId: 'DB', panelUnplaced: true, unplacedLoadCount: 1),
      ]);
    });

    test('feeders are never counted as loads; a fully placed board is clean',
        () {
      final p = ElectricalProject(panels: [
        ElectricalPanel(id: 'A', name: 'A', layoutPos: _at(0, 0), circuits: [
          const ElectricalCircuit(id: 'f', name: 'F', feedsPanelId: 'B'),
          ElectricalCircuit(id: 'l', name: 'L', loadPos: _at(5, 5)),
        ]),
        ElectricalPanel(id: 'B', name: 'B', layoutPos: _at(9, 9)),
      ]);
      expect(electricalPlacementDefects(p), isEmpty);
    });

    test('the counts match the ground-plan list of the same project', () {
      // MDP and LP-1 are homed on the ground sheet: 2 + 1 = the 3 the list
      // counts there; LP-3 (homed through MDP) is the listed panel.
      final d = electricalPlacementDefects(_project());
      final loads = d
          .where((x) => x.panelId == 'MDP' || x.panelId == 'LP1')
          .fold<int>(0, (s, x) => s + x.unplacedLoadCount);
      expect(data.unplaced,
          contains('$loads beban belum ditempatkan (panel di lembar ini)'));
      expect(d.where((x) => x.panelUnplaced).map((x) => x.panelId), ['LP3']);
    });

    test('order invariance: shuffled panels / circuits, same result', () {
      final base = electricalPlacementDefects(_project());
      final rev = ElectricalProject(panels: [
        for (final p in _project().panels.reversed)
          ElectricalPanel(
            id: p.id,
            name: p.name,
            tag: p.tag,
            layoutPos: p.layoutPos,
            sourceType: p.sourceType,
            fedByCircuitId: p.fedByCircuitId,
            circuits: p.circuits.reversed.toList(),
          ),
      ]);
      expect(electricalPlacementDefects(rev), base);
    });
  });
}
