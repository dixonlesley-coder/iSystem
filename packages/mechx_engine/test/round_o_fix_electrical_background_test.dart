/// Round O fix (2026-11-28) — the electrical layout over an architectural
/// background:
///  * the background is cut away under every device symbol, tag block and
///    figure, in the PDF and the DXF (the mechanical plan's knockout rule);
///  * a background may coarsen an issued layout by at most ONE scale rung
///    over the scale its devices alone print at; beyond that the sheet is a
///    part plan (a window one rung coarser than the devices' scale) and the
///    background is cut at the window, in both formats.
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
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

const double _mpp = 0.02;

DrawingChrome _chrome() => const DrawingChrome(
      drawingNumber: 'E-101',
      issuedLayout: true,
    );

/// A [w] x [h] px sheet whose background is its outline, one wall through
/// (x, 0)-(x, h) at [wallX] and one room circle.
VectorPlanUnderlay _underlay(double w, double h, {double wallX = 215}) =>
    VectorPlanUnderlay(
      drawing: DxfDrawing(
        polylines: [
          DxfPolyline([
            const DxfPoint(0, 0),
            DxfPoint(w, 0),
            DxfPoint(w, h),
            DxfPoint(0, h),
          ], closed: true),
          DxfPolyline([DxfPoint(wallX, 0), DxfPoint(wallX, h)]),
        ],
        circles: const [],
        arcs: const [],
        bounds: DxfBounds(0, 0, w, h),
      ),
      sheetWidthPx: w,
      sheetHeightPx: h,
      frame: DxfBounds(0, 0, w, h),
    );

ElectricalPlanData _data() => buildElectricalPlanData(
      project: const ElectricalProject(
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
      ),
      sheetId: 's0',
      floorIndex: 0,
      calibrations: const {'s0': ScaleCalibration(_mpp)},
      building: const BuildingLevels([Floor('Ground', Length(4.0))]),
    );

int? _n(ElectricalPlanData d, VectorPlanUnderlay? u) =>
    electricalPlanPlottedScaleDenominator(
        data: d,
        projectName: 'P',
        sheetName: 'Ground',
        dateString: '2026-11-28',
        chrome: _chrome(),
        metersPerPixel: _mpp,
        underlay: u);

LabelBox? _window(ElectricalPlanData d, VectorPlanUnderlay? u) =>
    electricalPlanUnderlayWindowPx(
        data: d,
        projectName: 'P',
        sheetName: 'Ground',
        dateString: '2026-11-28',
        chrome: _chrome(),
        metersPerPixel: _mpp,
        underlay: u);

/// Background stroke segments of a layout PDF, page points.
List<(double, double, double, double)> _greySegments(String pdf) {
  final start = pdf.indexOf('0.75 0.75 0.75 RG\n0.37 w\n');
  if (start < 0) return const [];
  final out = <(double, double, double, double)>[];
  final re = RegExp(r'^([-0-9.]+) ([-0-9.]+) m ([-0-9.]+) ([-0-9.]+) l S$');
  for (final line in pdf.substring(start).split('\n').skip(2)) {
    final m = re.firstMatch(line);
    if (m == null) break;
    out.add((
      double.parse(m.group(1)!),
      double.parse(m.group(2)!),
      double.parse(m.group(3)!),
      double.parse(m.group(4)!),
    ));
  }
  return out;
}

void main() {
  final data = _data();

  // The fit area of an issued A3 layout: the 1190.55 x 841.89 pt page less
  // the 48 pt margins, the 190 pt strip and its 8 pt gap, less the 7.5 mm
  // fit margin each side:
  //   W = 1190.55 - 96 - 190 - 8 - 2 x 21.26 = 854.03 pt = 301.3 mm
  //   H = 841.89 - 96 - 2 x 21.26           = 703.37 pt = 248.1 mm
  // Devices: 400 px x 0.02 = 8.0 m wide -> 8000 / 301.3 = 26.6 -> 1 : 50.
  test('one rung is allowed: the whole background is drawn', () {
    expect(_n(data, null), 50);
    // 1000 x 500 px = 20 x 10 m -> max(20000 / 301.3, 10000 / 248.1) = 66.4
    // -> 1 : 100, one rung coarser than the devices' 1 : 50.
    final u = _underlay(1000, 500);
    expect(_n(data, u), 100);
    expect(_window(data, u), isNull);
  });

  test('more than one rung: a part plan one rung coarser than the devices',
      () {
    // 4000 x 2000 px = 80 x 40 m -> 80000 / 301.3 = 265.5 -> 1 : 500, three
    // rungs coarser than 1 : 50 -> the layout issues at 1 : 100.
    final u = _underlay(4000, 2000);
    expect(_n(data, u), 100);
    final w = _window(data, u)!;
    // The window is the fit area at 1 : 100: 301.3 mm x 100 = 30.13 m =
    // 1506.4 px wide, 248.1 mm x 100 = 24.81 m = 1240.7 px high.
    const fitW = 1190.55 - 96 - kSheetStripW - kSheetStripGap -
        2 * kIssuedPlanFitMarginPt;
    const fitH = 841.89 - 96 - 2 * kIssuedPlanFitMarginPt;
    const pxPerPt = 100 * (25.4 / 72) / (_mpp * 1000);
    expect(w.maxX - w.minX, closeTo(fitW * pxPerPt, 1e-6));
    expect(w.maxY - w.minY, closeTo(fitH * pxPerPt, 1e-6));
    expect(w.maxX - w.minX, closeTo(1506.4, 0.5));
    expect(w.maxY - w.minY, closeTo(1240.7, 0.5));
    // Centred on the devices (x 200..600, y 200) and moved to stay over the
    // background: both would start left / above the sheet, so the window
    // starts at the sheet's corner.
    expect(w.minX, 0);
    expect(w.minY, 0);
    // The devices stay inside it.
    expect(w.maxX, greaterThan(600));
    expect(w.maxY, greaterThan(200));
  });

  test('a part plan cuts the background at the window, PDF and DXF', () {
    final u = _underlay(4000, 2000);
    final w = _window(data, u)!;
    final pdf = latin1.decode(electricalPlanToPdf(
        data: data,
        projectName: 'P',
        sheetName: 'Ground',
        dateString: '2026-11-28',
        chrome: _chrome(),
        metersPerPixel: _mpp,
        underlay: u));
    final segs = _greySegments(pdf);
    expect(segs, isNotEmpty);
    // Every background stroke lies inside the viewport: left of the strip
    // and inside the frame.
    const stripX0 = 1190.55 - 48 - kSheetStripW;
    for (final (x1, y1, x2, y2) in segs) {
      for (final (x, y) in [(x1, y1), (x2, y2)]) {
        expect(x, inInclusiveRange(48, stripX0 - kSheetStripGap + 0.01));
        expect(y, inInclusiveRange(48, 841.89 - 48 + 0.01));
      }
    }
    final dxf = electricalPlanToDxf(
        data: data,
        projectName: 'P',
        sheetName: 'Ground',
        chrome: _chrome(),
        metersPerPixel: _mpp,
        plottedScaleDenominator: _n(data, u),
        underlay: u,
        underlayWindowPx: w);
    // World millimetres: 1 px = 20 mm, y negated.
    final re = RegExp(
        r'LINE\n8\nG-ANNO-UNDR\n62\n8\n10\n([-0-9.]+)\n20\n([-0-9.]+)\n'
        r'11\n([-0-9.]+)\n21\n([-0-9.]+)\n');
    final lines = re.allMatches(dxf).toList();
    expect(lines, isNotEmpty);
    for (final m in lines) {
      for (final (gx, gy) in [(1, 2), (3, 4)]) {
        final x = double.parse(m.group(gx)!) / 20;
        final y = -double.parse(m.group(gy)!) / 20;
        expect(x, inInclusiveRange(w.minX - 0.01, w.maxX + 0.01));
        expect(y, inInclusiveRange(w.minY - 0.01, w.maxY + 0.01));
      }
    }
  });

  test('the background is cut away under a tag block, PDF and DXF', () {
    // The MDP panel sits at x 200; its tag block starts right of the
    // symbol, so a wall at x 215 would run through the symbol / the tag.
    final u = _underlay(1000, 500);
    final pdf = latin1.decode(electricalPlanToPdf(
        data: data,
        projectName: 'P',
        sheetName: 'Ground',
        dateString: '2026-11-28',
        chrome: _chrome(),
        metersPerPixel: _mpp,
        underlay: u));
    // The wall is one vertical stroke without knockouts; with them it is
    // written as the parts either side of the panel.
    final vertical = _greySegments(pdf)
        .where((s) => (s.$1 - s.$3).abs() < 0.01 && (s.$2 - s.$4).abs() > 1)
        .toList();
    // Outline west + east + the wall in (at least) two parts.
    expect(vertical.length, greaterThanOrEqualTo(4));
    final wallX = vertical
        .map((s) => s.$1)
        .where((x) => vertical.where((s) => (s.$1 - x).abs() < 0.01).length >= 2)
        .first;
    final parts = vertical.where((s) => (s.$1 - wallX).abs() < 0.01).toList()
      ..sort((a, b) => a.$2.compareTo(b.$2));
    // A real gap between the parts (the panel symbol is 24 pt high).
    final gap = [parts[1].$2, parts[1].$4].reduce((a, b) => a < b ? a : b) -
        [parts[0].$2, parts[0].$4].reduce((a, b) => a > b ? a : b);
    expect(gap, greaterThan(20));

    final dxf = electricalPlanToDxf(
        data: data,
        projectName: 'P',
        sheetName: 'Ground',
        chrome: _chrome(),
        metersPerPixel: _mpp,
        plottedScaleDenominator: _n(data, u),
        underlay: u);
    // The wall x = 215 px = 4300 mm is written in two LINEs in the DXF too.
    final wall = RegExp(r'LINE\n8\nG-ANNO-UNDR\n62\n8\n10\n4300(\.0+)?\n')
        .allMatches(dxf)
        .length;
    expect(wall, greaterThanOrEqualTo(2));
    // Without a background the output is unchanged by the fix (no slot left).
    expect(dxf, isNot(contains('MECHX-ELEC-UNDERLAY')));
    expect(pdf, isNot(contains('MECHX-ELEC-UNDERLAY')));
  });
}
