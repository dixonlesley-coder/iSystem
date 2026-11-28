/// Consultant-draft round D (2026-11-28) — the architectural BACKGROUND: an
/// imported plan prints first, in screened grey at the background pen
/// (0.13 mm = 0.37 pt), on its own DXF layer (`G-ANNO-UNDR`, ACI 8), and an
/// electrical layout's PDF and DXF either both carry a vector background or
/// neither does.
library;

import 'dart:convert';

import 'package:mechx_engine/electrical/geo_length.dart';
import 'package:mechx_engine/electrical/load_kind.dart';
import 'package:mechx_engine/electrical/model.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/dxf_drawing.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/electrical_plan_export.dart';
import 'package:mechx_engine/report/line_weights.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

void main() {
  // A 1000 × 500 sheet-pixel frame; world (0,0)–(1000,500) maps 1:1
  // (k = 1000 / 1000), y flipped: world (x, y) → sheet px (x, 500 − y).
  const underlay = VectorPlanUnderlay(
    drawing: DxfDrawing(
      polylines: [
        DxfPolyline([DxfPoint(0, 0), DxfPoint(1000, 0)]),
        DxfPolyline([DxfPoint(100, 100), DxfPoint(100, 400)]),
      ],
      circles: [DxfCircle(DxfPoint(500, 250), 8)],
      arcs: [],
      bounds: DxfBounds(0, 0, 1000, 500),
    ),
    sheetWidthPx: 1000,
    sheetHeightPx: 500,
    frame: DxfBounds(0, 0, 1000, 500),
  );

  group('background pen', () {
    test('the underlay strokes at the 0.13 mm background pen (0.37 pt)', () {
      expect(kUnderlayStrokePt, lwPt(kLwBackgroundMm));
      // 0.13 × 72 / 25.4 = 0.3685… → '0.37' at the exporters' 2 dp.
      final ops = pdfVectorUnderlayOps(underlay,
          tx: (x) => x, ty: (y) => -y, pageScale: 1);
      expect(ops, startsWith('0.75 0.75 0.75 RG\n0.37 w\n'));
      // The grey is the one screened background grey.
      expect(kUnderlayGrey, 0.75);
    });

    test('the DXF layer states the same pen as the PDF stroke', () {
      expect(dxfLayerLineweightMm(kDxfLayerUnderlay), kLwBackgroundMm);
      expect(lwPt(dxfLayerLineweightMm(kDxfLayerUnderlay)).toStringAsFixed(2),
          kUnderlayStrokePt.toStringAsFixed(2));
      expect(dxfLineweightComments(const [kDxfLayerUnderlay]),
          '999\nLINEWEIGHT G-ANNO-UNDR = 0.13 mm\n');
    });
  });

  group('electrical layout background', () {
    const building = BuildingLevels([Floor('Ground', Length(4.0))]);
    const calib = {'s0': ScaleCalibration(0.02)};
    const project = ElectricalProject(
      id: 'p',
      name: 'Contoh',
      panels: [
        ElectricalPanel(
          id: 'MDP',
          name: 'MDP',
          tag: 'MDP',
          layoutPos: LayoutPos(sheetId: 's0', floorIndex: 0, x: 200, y: 200),
          circuits: [
            ElectricalCircuit(
                id: 'gen',
                name: 'General power',
                loadKind: LoadKind.general,
                loadW: 3000,
                loadPos:
                    LayoutPos(sheetId: 's0', floorIndex: 0, x: 600, y: 200)),
          ],
        ),
      ],
    );
    final data = buildElectricalPlanData(
      project: project,
      sheetId: 's0',
      floorIndex: 0,
      calibrations: calib,
      building: building,
    );
    String dxf({VectorPlanUnderlay? u, double? mpp = 0.02}) =>
        electricalPlanToDxf(
          data: data,
          projectName: 'Contoh',
          sheetName: 'Ground',
          metersPerPixel: mpp,
          plottedScaleDenominator: 100,
          underlay: u,
        );
    int count(String s, String needle) =>
        RegExp(RegExp.escape(needle)).allMatches(s).length;

    test('a null underlay is byte-identical and carries no background layer',
        () {
      final none = dxf();
      expect(none, isNot(contains(kDxfLayerUnderlay)));
      // Consultant-draft round F — the class layers' pens are stated on
      // every layout DXF; only the background pen is gated on a background.
      expect(none, isNot(contains('LINEWEIGHT $kDxfLayerUnderlay')));
      expect(none, contains('LINEWEIGHT '));
      // The legacy sheet-pixel drawing has no registered frame: an underlay
      // there is ignored, byte-identical to none.
      expect(dxf(u: underlay, mpp: null), dxf(mpp: null));
    });

    test('a vector underlay is emitted first on G-ANNO-UNDR, declared once',
        () {
      final s = dxf(u: underlay);
      // 2 LINEs + 1 CIRCLE, each on the layer with ACI 8 (group 62).
      expect(count(s, '\n8\n$kDxfLayerUnderlay\n62\n8\n'), 3);
      // The LAYER row in TABLES and the 999 pen statement.
      expect(s, contains('2\n$kDxfLayerUnderlay\n70\n0\n62\n8\n'));
      expect(s, contains('999\nLINEWEIGHT G-ANNO-UNDR = 0.13 mm\n'));
      // Emitted FIRST: before any electrical entity in ENTITIES.
      final ents = s.indexOf('2\nENTITIES\n');
      final firstUndr = s.indexOf('\n8\n$kDxfLayerUnderlay\n', ents);
      final firstElec = s.indexOf('\n8\nE-', ents);
      expect(firstUndr, greaterThan(ents));
      expect(firstUndr, lessThan(firstElec));
      // World millimetres: world (100,100) → sheet px (100, 400) → mm
      // (100 × 20, −400 × 20) = (2000, −8000). The 0.02 m/px calibration is
      // 20 mm per sheet px.
      expect(s, contains('10\n2000.0\n20\n-8000.0\n'));
      // The circle radius 8 px × 20 = 160 mm.
      expect(s, contains('40\n160.0\n'));
      // Nothing else changed: stripping the background reproduces the
      // background-free drawing's ENTITIES body.
      final none = dxf();
      expect(s.substring(s.indexOf('0\nSECTION\n2\nENTITIES')),
          isNot(none.substring(none.indexOf('0\nSECTION\n2\nENTITIES'))));
      expect(
          s
              .substring(s.indexOf('0\nSECTION\n2\nENTITIES'))
              .replaceAll(
                  RegExp('0\n(LINE|CIRCLE)\n8\n$kDxfLayerUnderlay\n62\n8\n'
                      r'(?:(?:10|20|11|21|40)\n[^\n]*\n)+'),
                  ''),
          none.substring(none.indexOf('0\nSECTION\n2\nENTITIES')));
    });

    test('PDF and DXF carry the vector background together, or neither', () {
      String pdf({PlanUnderlay? u}) => latin1.decode(electricalPlanToPdf(
            data: data,
            projectName: 'Contoh',
            sheetName: 'Ground',
            dateString: '2026-11-28',
            metersPerPixel: 0.02,
            underlay: u,
          ));
      const undr = '0.75 0.75 0.75 RG\n0.37 w\n';
      expect(pdf(u: underlay), contains(undr));
      expect(dxf(u: underlay), contains('\n8\n$kDxfLayerUnderlay\n'));
      expect(pdf(), isNot(contains(undr)));
      expect(dxf(), isNot(contains('\n8\n$kDxfLayerUnderlay\n')));
    });
  });
}
